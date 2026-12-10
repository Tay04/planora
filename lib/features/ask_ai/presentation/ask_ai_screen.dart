import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/network/planora_api_client.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../itinerary/data/geo_weather_repository.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../data/ask_ai_repository.dart';
import 'widgets/phase4_ai_modals.dart';

/// Ask AI Workspace:
/// - Strict Firebase UID conversation isolation (brand-new users start completely empty!)
/// - Clean Empty State ("Where would you like to go?") + "Plan My Trip" prefill CTA
/// - Structured TravelPlanningState with inline Date Mode / Date Range / 1-30 Days / Interest Chips
/// - Real backend NDJSON progress motion (Reduce Motion safe) + Cancel Generation
/// - One-tap Build Itinerary supporting both Specific Dates & Flexible Duration (null dates)
class AskAiScreen extends ConsumerStatefulWidget {
  const AskAiScreen({super.key});

  @override
  ConsumerState<AskAiScreen> createState() => _AskAiScreenState();
}

class _AskAiScreenState extends ConsumerState<AskAiScreen> {
  static const String _planMyTripPrefill =
      'Help me plan a trip. I want to visit ';

  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();

  String? _boundUid;
  String? _activeConversationId;
  AiConversation? _optimisticConv;
  bool _isSending = false;
  bool _isBuildingTrip = false;
  AiProgressUpdate? _liveProgress;
  String? _errorMessage;
  CancelToken? _activeCancelToken;

  @override
  void initState() {
    super.initState();
    _boundUid = ref.read(authStateProvider).value?.uid;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumePendingTripContext();
      _consumePendingPrompt();
    });
  }

  @override
  void dispose() {
    _activeCancelToken?.cancel('Screen disposed');
    _inputCtrl.dispose();
    _inputFocusNode.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _resetLocalStateForUser(String? newUid) {
    _activeCancelToken?.cancel('User switched or signed out');
    _activeCancelToken = null;
    _boundUid = newUid;
    _activeConversationId = null;
    _optimisticConv = null;
    _isSending = false;
    _isBuildingTrip = false;
    _liveProgress = null;
    _errorMessage = null;
    _inputCtrl.clear();
  }

  void _consumePendingPrompt() {
    final pending = ref.read(pendingAiPromptProvider);
    if (pending != null && pending.trim().isNotEmpty) {
      ref.read(pendingAiPromptProvider.notifier).setPrompt(null);
      if (pending.trim().toLowerCase().startsWith('help me plan a')) {
        _activeConversationId = null;
      }
      _sendPrompt(promptText: pending);
    }
  }

  /// Auto-creates or resumes a Trip-specific Ask AI conversation pre-hydrated
  /// with the existing Trip Plan's destination, dates/duration, group size,
  /// budget, currency, interests, and current stops so AI never re-asks them.
  Future<void> _consumePendingTripContext() async {
    final trip = ref.read(pendingAiTripContextProvider);
    if (trip == null) return;
    ref.read(pendingAiTripContextProvider.notifier).setTrip(null);

    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final convRepo = ref.read(aiConversationRepositoryProvider);
    final existingList =
        ref.read(aiConversationsStreamProvider).value ?? const <AiConversation>[];
    final existingStops =
        ref.read(tripStopsProvider(trip.id)).value ?? const <TripStop>[];
    final profile = ref.read(userProfileProvider).value;

    AiConversation? linked;
    for (final c in existingList) {
      if (c.planningState.linkedTripId == trip.id) {
        linked = c;
        break;
      }
    }

    final convId = linked?.id ?? 'trip-${trip.id}';
    final hydratedState = TravelPlanningState.fromTrip(
      trip,
      conversationId: convId,
      userId: user.uid,
      existingStops: existingStops,
      travelTaste: profile?.travelTaste,
    );

    if (linked != null) {
      final refreshed = linked.copyWith(
        title: trip.title,
        planningState: hydratedState,
        updatedAt: DateTime.now(),
      );
      await convRepo.saveConversation(user.uid, refreshed);
      if (!mounted) return;
      setState(() {
        _activeConversationId = refreshed.id;
        _optimisticConv = refreshed;
        _errorMessage = null;
      });
      _scrollToBottom();
      return;
    }

    final currency = trip.budgetCurrency ?? trip.ledgerConfig.baseCurrency;
    final budgetAmt =
        ((trip.userBudgetMinor ?? trip.ledgerConfig.budgetMinor) / 100.0)
            .toStringAsFixed(0);
    final stopsNote = existingStops.isEmpty
        ? 'no activities scheduled yet'
        : '${existingStops.length} existing ${existingStops.length == 1 ? 'stop' : 'stops'} (${existingStops.take(3).map((s) => s.title).join(', ')})';

    final welcomeMsg = AiChatMessage(
      id: 'trip-welcome-${DateTime.now().microsecondsSinceEpoch}',
      role: 'assistant',
      text:
          'I\'ve loaded your "${trip.title}" plan for ${hydratedState.destination} (${trip.formattedDateRange} · ${hydratedState.groupSize} ${hydratedState.groupSize == 1 ? 'traveller' : 'travellers'} · $currency $budgetAmt budget · $stopsNote).\n\nTell me what you\'d like to explore or pick a quick suggestion below—I already have your trip details and won\'t ask for them again.',
      createdAt: DateTime.now(),
      suggestions: const [
        'Recommend must-do activities for this trip',
        'Find local food spots & hidden gems',
        'Help me plan a balanced day-by-day route',
      ],
      provider: 'planora-context',
    );

    final created = AiConversation(
      id: convId,
      userId: user.uid,
      title: trip.title,
      planningState: hydratedState,
      messages: [welcomeMsg],
      updatedAt: DateTime.now(),
    );

    await convRepo.saveConversation(user.uid, created);
    if (!mounted) return;
    setState(() {
      _activeConversationId = created.id;
      _optimisticConv = created;
      _errorMessage = null;
    });
    _scrollToBottom();
  }

  List<String> _buildDestinationExperienceOptions(
    TravelPlanningState state,
  ) {
    final dest = (state.destination ?? 'your destination').split(',').first.trim();
    return [
      'Signature Landmarks & Local Culture in $dest',
      'Street Food, Markets & Local Dining in $dest',
      'Neighborhood Walks, Parks & Hidden Gems',
      'Evening Views, Night Markets & Nightlife',
    ];
  }

  List<String> _mapExperiencesToInterests(List<String> experiences) {
    final out = <String>[];
    for (final exp in experiences) {
      final low = exp.toLowerCase();
      if (low.contains('culture') || low.contains('landmark')) {
        if (!out.contains('Culture')) out.add('Culture');
      }
      if (low.contains('food') || low.contains('dining') || low.contains('market')) {
        if (!out.contains('Food')) out.add('Food');
      }
      if (low.contains('walk') || low.contains('park') || low.contains('hidden')) {
        if (!out.contains('Relaxation')) out.add('Relaxation');
      }
      if (low.contains('night') || low.contains('evening')) {
        if (!out.contains('Nightlife')) out.add('Nightlife');
      }
    }
    return out.isEmpty ? const ['Culture', 'Food'] : out;
  }

  /// Prefills the message input field without auto-sending or creating a conversation.
  void _handlePlanMyTripTap() {
    _inputCtrl.value = const TextEditingValue(
      text: _planMyTripPrefill,
      selection: TextSelection.collapsed(offset: _planMyTripPrefill.length),
    );
    _inputFocusNode.requestFocus();
  }

  void _startNewConversationView() {
    _cancelGeneration();
    setState(() {
      _activeConversationId = null;
      _optimisticConv = null;
      _errorMessage = null;
      _liveProgress = null;
    });
  }

  void _cancelGeneration() {
    if (_activeCancelToken != null && !_activeCancelToken!.isCancelled) {
      _activeCancelToken!.cancel('Cancelled by user');
    }
    _activeCancelToken = null;
    if (mounted && _isSending) {
      setState(() {
        _isSending = false;
        _liveProgress = null;
        _errorMessage = 'Generation cancelled. No incomplete itinerary was saved.';
      });
    }
  }

  AiConversation? _resolveActiveConversation(List<AiConversation> list) {
    if (_activeConversationId == null) return null;
    for (final c in list) {
      if (c.id == _activeConversationId) return c;
    }
    if (_optimisticConv?.id == _activeConversationId) {
      return _optimisticConv;
    }
    return null;
  }

  Future<void> _sendPrompt({
    String? promptText,
    Map<String, dynamic>? structuredSelection,
  }) async {
    final text = (promptText ?? _inputCtrl.text).trim();
    if (text.isEmpty || _isSending) return;

    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    if (promptText == null) _inputCtrl.clear();

    final convRepo = ref.read(aiConversationRepositoryProvider);
    final existingList = ref.read(aiConversationsStreamProvider).value ?? const [];
    final existingConv = _resolveActiveConversation(existingList);

    // Create a conversation ID ONLY once the user actually sends their first message!
    final convId = existingConv?.id ??
        'conv-${DateTime.now().microsecondsSinceEpoch}';
    final initialState = existingConv?.planningState ??
        TravelPlanningState.empty(conversationId: convId, userId: user.uid);

    final userMsg = AiChatMessage(
      id: 'user-${DateTime.now().microsecondsSinceEpoch}',
      role: 'user',
      text: text,
      createdAt: DateTime.now(),
    );

    final title = existingConv != null
        ? existingConv.title
        : (text.length > 42 ? '${text.substring(0, 42)}...' : text);

    final workingConv = (existingConv ??
            AiConversation(
              id: convId,
              userId: user.uid,
              title: title,
              planningState: initialState,
              messages: const [],
              updatedAt: DateTime.now(),
            ))
        .copyWith(
      updatedAt: DateTime.now(),
      messages: [...(existingConv?.messages ?? const []), userMsg],
    );

    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    setState(() {
      _activeConversationId = convId;
      _optimisticConv = workingConv;
      _isSending = true;
      _errorMessage = null;
      _liveProgress = const AiProgressUpdate(
        status: 'VALIDATING_INPUT',
        message: 'Understanding your request...',
      );
    });

    await convRepo.saveConversation(user.uid, workingConv);
    _scrollToBottom();

    try {
      final profile = ref.read(userProfileProvider).value;
      final aiRepo = ref.read(askAiRepositoryProvider);
      final linkedTripId = workingConv.planningState.linkedTripId;
      final tripSearchAction =
          structuredSelection?['tripSearchAction'] as String?;

      // ── Existing Trip Plan Flow (Images 2–5) ──
      // 1) Initial discovery/search request on a linked Trip Plan: search real
      //    places for this trip's destination and show the 2-part confirmation card.
      if (linkedTripId != null && tripSearchAction == null) {
        final destName = workingConv.planningState.destination ?? 'your destination';
        final days = workingConv.planningState.tripDuration ?? 3;
        final existingTitles = workingConv.planningState.existingStopTitles;

        if (mounted) {
          setState(() {
            _liveProgress = AiProgressUpdate(
              status: 'SEARCHING_PLACES',
              message: 'Searching top experiences in $destName...',
            );
          });
        }

        final foundPlaces = await ref
            .read(geoWeatherRepositoryProvider)
            .searchPlaces(query: '$destName attractions')
            .catchError((_) => const <PlaceSuggestion>[]);

        if (!mounted || cancelToken.isCancelled) return;

        final topHighlights = foundPlaces
            .where((p) => !existingTitles.any(
                  (e) => e.toLowerCase() == p.title.toLowerCase(),
                ))
            .take(4)
            .toList();

        final buffer = StringBuffer()
          ..writeln(
            'Here are tailored ideas for your $days-day trip to $destName (budget ${workingConv.planningState.budgetCurrency ?? 'USD'} ${workingConv.planningState.budgetAmount?.toStringAsFixed(0) ?? ''}):',
          )
          ..writeln();

        if (topHighlights.isNotEmpty) {
          for (final place in topHighlights) {
            buffer.writeln(
              '• ${place.title} (${place.category})${place.address.isNotEmpty ? ' — ${place.address}' : ''}',
            );
          }
        } else {
          buffer
            ..writeln('• Iconic cultural landmarks & heritage districts in $destName')
            ..writeln('• Popular local restaurants, cafes & food markets')
            ..writeln('• Scenic neighborhood walks & evening waterfront spots');
        }
        buffer
          ..writeln()
          ..write(
            'Confirm your preferred experience styles and how you\'d like to apply them to "${workingConv.planningState.linkedTripTitle ?? 'your trip'}" below:',
          );

        final options =
            _buildDestinationExperienceOptions(workingConv.planningState);
        final searchMsg = AiChatMessage(
          id: 'ai-${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          text: buffer.toString(),
          createdAt: DateTime.now(),
          uiAction: 'TRIP_SEARCH_OPTIONS',
          experienceOptions: options,
          provider: 'geoapify-search',
        );

        final completedConv = workingConv.copyWith(
          updatedAt: DateTime.now(),
          messages: [...workingConv.messages, searchMsg],
        );
        _optimisticConv = completedConv;
        await convRepo.saveConversation(user.uid, completedConv);
        return;
      }

      // 2) User chose Skip or Recommendations Only on the 2-part options card:
      if (linkedTripId != null &&
          (tripSearchAction == 'SKIP' ||
              tripSearchAction == 'RECOMMEND_ONLY')) {
        final destName = workingConv.planningState.destination ?? 'your trip';
        final replyText = tripSearchAction == 'SKIP'
            ? 'No problem—your "${workingConv.planningState.linkedTripTitle ?? 'trip'}" was not changed. Ask anytime if you want specific food, landmark, or day-by-day suggestions for $destName.'
            : 'Got it! I\'ve kept these $destName recommendations right here in chat without changing your "${workingConv.planningState.linkedTripTitle ?? 'trip'}" itinerary. Let me know whenever you\'re ready to add any of them.';
        final replyMsg = AiChatMessage(
          id: 'ai-${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          text: replyText,
          createdAt: DateTime.now(),
          provider: 'planora-context',
        );
        final completedConv = workingConv.copyWith(
          updatedAt: DateTime.now(),
          messages: [...workingConv.messages, replyMsg],
        );
        _optimisticConv = completedConv;
        await convRepo.saveConversation(user.uid, completedConv);
        return;
      }

      // 3) User confirmed SCHEDULE or CHECKLIST on a linked Trip Plan, OR standard Ask AI flow:
      var effectiveState = workingConv.planningState;
      var effectivePrompt = text;
      var applyMode = 'NEW_TRIP';

      if (linkedTripId != null &&
          (tripSearchAction == 'SCHEDULE' || tripSearchAction == 'CHECKLIST')) {
        applyMode = tripSearchAction!;
        final chosenExperiences = List<String>.from(
          (structuredSelection?['selectedExperiences'] as List?) ?? const [],
        );
        final mappedInterests = _mapExperiencesToInterests(chosenExperiences);
        effectiveState = effectiveState.copyWith(
          travelInterests: mappedInterests,
          additionalPreferences: chosenExperiences,
        );
        final existingNote = effectiveState.existingStopTitles.isEmpty
            ? ''
            : ' Avoid duplicating existing stops: ${effectiveState.existingStopTitles.join(', ')}.';
        effectivePrompt =
            'Generate a ${effectiveState.tripDuration ?? 3}-day itinerary for ${effectiveState.destination} '
            'focused on ${chosenExperiences.isNotEmpty ? chosenExperiences.join(', ') : mappedInterests.join(', ')}. '
            'Budget: ${effectiveState.budgetCurrency ?? 'USD'} ${effectiveState.budgetAmount?.toStringAsFixed(0) ?? '450'} '
            '(${effectiveState.budgetType ?? 'TOTAL_GROUP'}) for ${effectiveState.groupSize ?? 1} traveller(s).$existingNote';
      }

      final result = await aiRepo.sendMessage(
        conversationId: convId,
        prompt: effectivePrompt,
        planningState: effectiveState,
        travelTaste: profile?.travelTaste,
        history: workingConv.messages,
        structuredSelection:
            tripSearchAction != null ? null : structuredSelection,
        cancelToken: cancelToken,
        onProgress: (update) {
          if (!mounted || cancelToken.isCancelled) return;
          setState(() => _liveProgress = update);
        },
      );

      if (!mounted || cancelToken.isCancelled) return;

      final mergedPlanningState = linkedTripId != null
          ? result.planningState.copyWith(
              linkedTripId: linkedTripId,
              linkedTripTitle: workingConv.planningState.linkedTripTitle,
              existingStopTitles: workingConv.planningState.existingStopTitles,
            )
          : result.planningState;

      AiRouteCard? finalRouteCard = result.message.routeCard;
      if (finalRouteCard != null && applyMode == 'CHECKLIST') {
        finalRouteCard = AiRouteCard(
          title: finalRouteCard.title,
          city: finalRouteCard.city,
          country: finalRouteCard.country,
          countryCode: finalRouteCard.countryCode,
          travelDateMode: finalRouteCard.travelDateMode,
          startDate: finalRouteCard.startDate,
          endDate: finalRouteCard.endDate,
          tripDuration: finalRouteCard.tripDuration,
          preferredTravelPeriod: finalRouteCard.preferredTravelPeriod,
          days: finalRouteCard.days,
          currency: finalRouteCard.currency,
          totalEstimatedBudgetMinor: finalRouteCard.totalEstimatedBudgetMinor,
          budgetSummary: finalRouteCard.budgetSummary,
          weatherNotice: finalRouteCard.weatherNotice,
          dateFlexibilityNote: finalRouteCard.dateFlexibilityNote,
          highlights: finalRouteCard.highlights,
          stops: finalRouteCard.stops
              .map(
                (s) => AiStopDraft(
                  dayIndex: 0,
                  title: s.title,
                  category: s.category,
                  startTime: s.startTime,
                  endTime: s.endTime,
                  note: s.note,
                  address: s.address,
                  lat: s.lat,
                  lng: s.lng,
                  estimatedCostMinor: s.estimatedCostMinor,
                  estimatedCostUsd: s.estimatedCostUsd,
                  requiresAdvanceBooking: s.requiresAdvanceBooking,
                  transitToNext: s.transitToNext,
                ),
              )
              .toList(),
        );
      }

      final updatedTitle = linkedTripId != null
          ? (workingConv.planningState.linkedTripTitle ?? workingConv.title)
          : (mergedPlanningState.destination != null
              ? '${mergedPlanningState.destination!} Trip'
              : workingConv.title);

      final assistantMsg = AiChatMessage(
        id: result.message.id,
        role: result.message.role,
        text: finalRouteCard != null && linkedTripId != null
            ? (applyMode == 'CHECKLIST'
                ? 'I\'ve organized ${finalRouteCard.stops.length} tailored ideas for "${workingConv.planningState.linkedTripTitle}". Confirm below to add them to your Unscheduled checklist without creating a duplicate trip.'
                : 'Your ${finalRouteCard.stops.length} tailored activities are ready for "${workingConv.planningState.linkedTripTitle}". Confirm below to add them directly into your existing itinerary.')
            : result.message.text,
        createdAt: result.message.createdAt,
        suggestions: result.message.suggestions,
        uiAction: result.message.uiAction,
        currencyOptions: result.message.currencyOptions,
        applyMode: applyMode,
        routeCard: finalRouteCard,
        provider: result.message.provider,
        isMock: result.message.isMock,
        fallbackUsed: result.message.fallbackUsed,
      );

      final completedConv = workingConv.copyWith(
        title: updatedTitle,
        planningState: mergedPlanningState,
        messages: [...workingConv.messages, assistantMsg],
        updatedAt: DateTime.now(),
      );

      _optimisticConv = completedConv;
      await convRepo.saveConversation(user.uid, completedConv);
    } on ApiException catch (e) {
      if (mounted && e.code != 'GENERATION_CANCELLED') {
        setState(() => _errorMessage = e.message);
      }
    } catch (_) {
      if (mounted && !cancelToken.isCancelled) {
        setState(
          () => _errorMessage =
              'Could not reach Planora AI right now. Check your backend server or retry.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSending = false;
          _liveProgress = null;
        });
        _scrollToBottom();
      }
      if (_activeCancelToken == cancelToken) {
        _activeCancelToken = null;
      }
    }
  }

  Future<void> _deleteConversation(AiConversation conv) async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;
    await ref.read(aiConversationRepositoryProvider).deleteConversation(
          user.uid,
          conv.id,
        );
    if (_activeConversationId == conv.id && mounted) {
      setState(() => _activeConversationId = null);
    }
  }

  Future<void> _buildItineraryFromCard(
    AiRouteCard card,
    TravelPlanningState state, {
    String applyMode = 'NEW_TRIP',
  }) async {
    if (_isBuildingTrip) return;
    setState(() => _isBuildingTrip = true);

    try {
      final user = ref.read(authStateProvider).value;
      final profile = ref.read(userProfileProvider).value;
      final repo = ref.read(tripRepositoryProvider);

      final uid = user?.uid ?? '';
      final ownerName = profile?.displayName ?? user?.displayName ?? 'Traveler';
      final ownerInitials = profile?.initials ?? 'TR';

      // ── Existing Linked Trip Plan: append stops to THIS trip (NEVER duplicate!) ──
      if (state.linkedTripId != null && state.linkedTripId!.isNotEmpty) {
        final targetTripId = state.linkedTripId!;
        final existingTrip = ref.read(tripDetailProvider(targetTripId)).value;
        final existingStops =
            ref.read(tripStopsProvider(targetTripId)).value ?? const <TripStop>[];
        final existingTitles = existingStops
            .map((s) => s.title.trim().toLowerCase())
            .toSet();

        final maxRankByDay = <int, double>{};
        for (final s in existingStops) {
          final prev = maxRankByDay[s.dayIndex] ?? 0.0;
          if (s.orderRank > prev) maxRankByDay[s.dayIndex] = s.orderRank;
        }

        final maxDays = existingTrip?.totalDays ?? state.tripDuration ?? card.days;
        int addedCount = 0;

        for (final draft in card.stops) {
          if (existingTitles.contains(draft.title.trim().toLowerCase())) {
            continue;
          }
          final targetDay = applyMode == 'CHECKLIST'
              ? 0
              : draft.dayIndex.clamp(1, maxDays);
          final nextRank = (maxRankByDay[targetDay] ?? 0.0) + 1000.0;
          maxRankByDay[targetDay] = nextRank;
          existingTitles.add(draft.title.trim().toLowerCase());

          await repo.addStop(
            targetTripId,
            TripStop(
              id: '',
              dayIndex: targetDay,
              orderRank: nextRank,
              title: draft.title,
              category: draft.category,
              startTime: draft.startTime,
              endTime: draft.endTime,
              statusBadge: draft.requiresAdvanceBooking ? 'BOOK AHEAD' : null,
              note: draft.note,
              address: draft.address,
              lat: draft.lat,
              lng: draft.lng,
              transitToNext: draft.transitToNext,
              updatedBy: uid,
            ),
          );
          addedCount += 1;
        }

        if (existingTrip != null && !existingTrip.createdWithAI) {
          await repo.updateTrip(existingTrip.copyWith(createdWithAI: true));
        }

        if (!mounted) return;
        final tripLabel =
            existingTrip?.title ?? state.linkedTripTitle ?? 'your trip';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              applyMode == 'CHECKLIST'
                  ? 'Added $addedCount ideas to Unscheduled in "$tripLabel"'
                  : 'Updated "$tripLabel" with $addedCount activities',
            ),
          ),
        );
        context.push('/plan/$targetTripId');
        return;
      }

      // ── Standalone Ask AI Flow: create a brand-new Trip Plan ──
      final firstWithCoords = card.stops.firstWhere(
        (s) => s.lat != 0 || s.lng != 0,
        orElse: () => card.stops.first,
      );

      final isFlexible = card.isFlexible;
      final parsedStart =
          !isFlexible && card.startDate != null ? DateTime.tryParse(card.startDate!) : null;
      final parsedEnd =
          !isFlexible && card.endDate != null ? DateTime.tryParse(card.endDate!) : null;

      final summary = card.budgetSummary;
      final createdTrip = await repo.createTrip(
        uid: uid,
        ownerName: ownerName,
        ownerInitials: ownerInitials,
        title: card.title,
        destinationCity: card.city,
        destinationCountry: card.country,
        destinationLat: firstWithCoords.lat,
        destinationLng: firstWithCoords.lng,
        travelDateMode: card.travelDateMode,
        startDate: isFlexible ? null : parsedStart,
        endDate: isFlexible ? null : parsedEnd,
        tripDuration: card.tripDuration,
        preferredTravelPeriod: card.preferredTravelPeriod,
        groupSize: summary?.groupSize ?? state.groupSize,
        budgetType: summary?.budgetType ?? state.budgetType,
        budgetCurrency: summary?.userBudgetCurrency ?? state.budgetCurrency,
        userBudgetMinor: summary != null
            ? (summary.userBudgetAmount * 100).round()
            : (state.budgetAmount != null
                ? (state.budgetAmount! * 100).round()
                : null),
        createdWithAI: true,
        baseCurrency: card.currency,
        budgetMinor: card.totalEstimatedBudgetMinor > 0
            ? card.totalEstimatedBudgetMinor
            : 0,
      );

      final dayCounters = <int, int>{};
      for (final draft in card.stops) {
        final idxInDay = (dayCounters[draft.dayIndex] ?? 0) + 1;
        dayCounters[draft.dayIndex] = idxInDay;
        await repo.addStop(
          createdTrip.id,
          TripStop(
            id: '',
            dayIndex: draft.dayIndex,
            orderRank: idxInDay * 1000.0,
            title: draft.title,
            category: draft.category,
            startTime: draft.startTime,
            endTime: draft.endTime,
            statusBadge: draft.requiresAdvanceBooking ? 'BOOK AHEAD' : null,
            note: draft.note,
            address: draft.address,
            lat: draft.lat,
            lng: draft.lng,
            transitToNext: draft.transitToNext,
            updatedBy: uid,
          ),
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved "${createdTrip.title}" to Plans (${card.stops.length} stops)',
          ),
        ),
      );
      context.push('/plan/${createdTrip.id}');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save itinerary to Plans: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isBuildingTrip = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      final target = _scrollCtrl.position.maxScrollExtent + 160;
      if (reduceMotion) {
        _scrollCtrl.jumpTo(target);
      } else {
        _scrollCtrl.animateTo(
          target,
          duration: PlanoraDurations.normal,
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _openMobileConversationsSheet(List<AiConversation> conversations) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: PlanoraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(PlanoraRadii.card)),
      ),
      builder: (ctx) {
        final maxSheetHeight = MediaQuery.sizeOf(ctx).height * 0.72;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxSheetHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                PlanoraSpacing.md,
                PlanoraSpacing.sm,
                PlanoraSpacing.md,
                PlanoraSpacing.md,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: PlanoraColors.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'CONVERSATIONS (${conversations.length})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.monoKicker,
                        ),
                      ),
                      const SizedBox(width: 8),
                      PlanoraButton(
                        label: 'New Conversation',
                        icon: LucideIcons.plus,
                        variant: PlanoraButtonVariant.softAccent,
                        compact: true,
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _startNewConversationView();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (conversations.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          'No conversations yet. Start by sending your first message.',
                          style: PlanoraTypography.bodySmall,
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: conversations.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final conv = conversations[index];
                          final selected = conv.id == _activeConversationId;
                          return PlanoraCard(
                            backgroundColor: selected
                                ? PlanoraColors.accentSoft
                                : PlanoraColors.surfaceSecondary,
                            borderColor: selected
                                ? PlanoraColors.accentBorder
                                : PlanoraColors.border,
                            padding: const EdgeInsets.all(12),
                            onTap: () {
                              setState(() {
                                _activeConversationId = conv.id;
                                _errorMessage = null;
                              });
                              Navigator.of(ctx).pop();
                            },
                            child: Row(
                              children: [
                                const Icon(
                                  LucideIcons.messageSquare,
                                  size: 16,
                                  color: PlanoraColors.accentInk,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    conv.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PlanoraTypography.titleSmall,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Delete conversation',
                                  icon: const Icon(
                                    LucideIcons.trash2,
                                    size: 15,
                                    color: PlanoraColors.inkMuted,
                                  ),
                                  onPressed: () {
                                    Navigator.of(ctx).pop();
                                    _deleteConversation(conv);
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Enforce strict user isolation whenever Firebase Auth UID changes!
    final activeUid = ref.watch(authStateProvider).value?.uid;
    if (_boundUid != activeUid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() => _resetLocalStateForUser(activeUid));
        }
      });
    }

    ref.listen<String?>(pendingAiPromptProvider, (prev, next) {
      if (next != null && next.trim().isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _consumePendingPrompt();
        });
      }
    });

    ref.listen<Trip?>(pendingAiTripContextProvider, (prev, next) {
      if (next != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _consumePendingTripContext();
        });
      }
    });

    final isDemo = ref.watch(offlineDemoModeProvider);
    final conversations =
        ref.watch(aiConversationsStreamProvider).value ?? const <AiConversation>[];
    final activeConv = _resolveActiveConversation(conversations);
    final pad = context.horizontalPadding;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    final chatWorkspace = Column(
      children: [
        // Top Header Bar
        Padding(
          padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 10),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text('Ask AI', style: PlanoraTypography.headlineLarge),
                            PlanoraStatusTag(
                              label: isDemo ? 'OFFLINE DEMO' : 'GEMINI AI',
                              tone: isDemo
                                  ? PlanoraTagTone.ochre
                                  : PlanoraTagTone.sage,
                            ),
                          ],
                        ),
                        if (activeConv != null &&
                            activeConv.planningState.linkedTripId != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: InkWell(
                              key: const ValueKey('ask-ai-linked-trip-pill'),
                              borderRadius: PlanoraRadii.pillBorder,
                              onTap: () => context.push(
                                '/plan/${activeConv.planningState.linkedTripId}',
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: PlanoraColors.accentSoft,
                                  borderRadius: PlanoraRadii.pillBorder,
                                  border: Border.all(
                                    color: PlanoraColors.accentBorder,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      LucideIcons.compass,
                                      size: 13,
                                      color: PlanoraColors.accentInk,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        activeConv
                                                .planningState.linkedTripTitle ??
                                            'Linked Trip',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PlanoraTypography.labelLarge
                                            .copyWith(
                                          fontSize: 12,
                                          color: PlanoraColors.accentInk,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    const Icon(
                                      LucideIcons.chevronRight,
                                      size: 13,
                                      color: PlanoraColors.accentInk,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: 'Photo Translate (Menus & Signs)',
                    child: InkWell(
                      key: const ValueKey('ask-ai-photo-translate-btn'),
                      borderRadius: PlanoraRadii.smBorder,
                      onTap: () => showPhotoTranslateDialog(context),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: context.isCompact ? 8 : 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: PlanoraColors.surface,
                          borderRadius: PlanoraRadii.smBorder,
                          border: Border.all(color: PlanoraColors.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              LucideIcons.languages,
                              size: 15,
                              color: PlanoraColors.sageInk,
                            ),
                            if (!context.isCompact) ...[
                              const SizedBox(width: 6),
                              Text(
                                'Translate',
                                style: PlanoraTypography.labelLarge.copyWith(
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message: 'Parse Travel Link / Notes',
                    child: InkWell(
                      key: const ValueKey('ask-ai-parse-link-btn'),
                      borderRadius: PlanoraRadii.smBorder,
                      onTap: () async {
                        final added = await showParseLinkDialog(context);
                        if (added != null && added > 0 && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Imported $added verified ${added == 1 ? 'stop' : 'stops'} into your trip.',
                              ),
                            ),
                          );
                        }
                      },
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: context.isCompact ? 8 : 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: PlanoraColors.surface,
                          borderRadius: PlanoraRadii.smBorder,
                          border: Border.all(color: PlanoraColors.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              LucideIcons.link2,
                              size: 15,
                              color: PlanoraColors.accentInk,
                            ),
                            if (!context.isCompact) ...[
                              const SizedBox(width: 6),
                              Text(
                                'Parse Link',
                                style: PlanoraTypography.labelLarge.copyWith(
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (!context.isExpanded) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Conversation history',
                      icon: const Icon(LucideIcons.history, size: 20),
                      onPressed: () =>
                          _openMobileConversationsSheet(conversations),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const Divider(height: 1),

        // Chat Body: Clean Empty State vs Active Conversation Thread
        Expanded(
          child: activeConv == null
              ? _AskAiEmptyState(
                  onPlanMyTrip: _handlePlanMyTripTap,
                )
              : ListView.builder(
                  controller: _scrollCtrl,
                  padding: EdgeInsets.fromLTRB(pad, 16, pad, 16),
                  itemCount: activeConv.messages.length + (_isSending ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == activeConv.messages.length) {
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _AiLiveProgressCard(
                              message: _liveProgress?.message ??
                                  'Understanding your request...',
                              status: _liveProgress?.status ?? 'VALIDATING_INPUT',
                              reduceMotion: reduceMotion,
                              onCancel: _cancelGeneration,
                            ),
                          ),
                        ),
                      );
                    }

                    final msg = activeConv.messages[index];
                    final isLatestAssistant = !msg.isUser &&
                        index == activeConv.messages.length - 1 &&
                        !_isSending;

                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: AnimatedOpacity(
                            opacity: 1,
                            duration: reduceMotion
                                ? Duration.zero
                                : PlanoraDurations.fast,
                            child: msg.isUser
                                ? _UserMessageBubble(message: msg)
                                : _AssistantMessageCard(
                                    message: msg,
                                    planningState: activeConv.planningState,
                                    showInteractiveControls: isLatestAssistant,
                                    isBuildingTrip: _isBuildingTrip,
                                    onSuggestionTap: (s) =>
                                        _sendPrompt(promptText: s),
                                    onStructuredReply: (text, selection) =>
                                        _sendPrompt(
                                      promptText: text,
                                      structuredSelection: selection,
                                    ),
                                    onBuildItinerary: (card) =>
                                        _buildItineraryFromCard(
                                      card,
                                      activeConv.planningState,
                                      applyMode: msg.applyMode,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),

        // Honest Error Banner with Retry
        if (_errorMessage != null)
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, 8),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: PlanoraCard(
                  backgroundColor: PlanoraColors.dangerSoft,
                  borderColor: PlanoraColors.danger,
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(
                        LucideIcons.circleAlert,
                        size: 16,
                        color: PlanoraColors.danger,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: PlanoraTypography.bodySmall.copyWith(
                            color: PlanoraColors.inkPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PlanoraButton(
                        label: 'Dismiss',
                        variant: PlanoraButtonVariant.ghost,
                        compact: true,
                        onPressed: () => setState(() => _errorMessage = null),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

        // Bottom Message Input Composer
        Container(
          decoration: const BoxDecoration(
            color: PlanoraColors.surface,
            border: Border(top: BorderSide(color: PlanoraColors.border)),
          ),
          padding: EdgeInsets.fromLTRB(pad, 10, pad, 12),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('ask-ai-message-input'),
                      controller: _inputCtrl,
                      focusNode: _inputFocusNode,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendPrompt(),
                      style: PlanoraTypography.bodyMedium,
                      decoration: InputDecoration(
                        hintText:
                            'Describe your destination, dates or days, group size, budget & interests...',
                        hintStyle: PlanoraTypography.bodySmall,
                        filled: true,
                        fillColor: PlanoraColors.surfaceSecondary,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: PlanoraRadii.mdBorder,
                          borderSide:
                              const BorderSide(color: PlanoraColors.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: PlanoraRadii.mdBorder,
                          borderSide:
                              const BorderSide(color: PlanoraColors.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: PlanoraRadii.mdBorder,
                          borderSide: const BorderSide(
                            color: PlanoraColors.accent,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (_isSending)
                    PlanoraButton(
                      label: 'Cancel',
                      icon: LucideIcons.x,
                      variant: PlanoraButtonVariant.secondary,
                      onPressed: _cancelGeneration,
                    )
                  else
                    PlanoraButton(
                      label: 'Send',
                      icon: LucideIcons.send,
                      variant: PlanoraButtonVariant.accent,
                      onPressed: () => _sendPrompt(),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    if (context.isExpanded) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Persistent 280px Conversations History Sidebar (Empty for new users!)
          Container(
            width: 280,
            decoration: const BoxDecoration(
              color: PlanoraColors.surface,
              border: Border(right: BorderSide(color: PlanoraColors.border)),
            ),
            padding: const EdgeInsets.all(PlanoraSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('CONVERSATIONS', style: PlanoraTypography.monoKicker),
                    PlanoraStatusTag(
                      label: '${conversations.length}',
                      tone: PlanoraTagTone.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                PlanoraButton(
                  label: 'New Conversation',
                  icon: LucideIcons.plus,
                  variant: PlanoraButtonVariant.primary,
                  compact: true,
                  fullWidth: true,
                  onPressed: _startNewConversationView,
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: conversations.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.messageSquareDashed,
                                  size: 26,
                                  color: PlanoraColors.inkMuted,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'No conversations yet',
                                  style: PlanoraTypography.titleSmall,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Your travel chats will appear here after you send your first message.',
                                  textAlign: TextAlign.center,
                                  style: PlanoraTypography.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: conversations.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, idx) {
                            final item = conversations[idx];
                            final selected = item.id == _activeConversationId;
                            final destLabel = item.planningState.destination;
                            return PlanoraCard(
                              backgroundColor: selected
                                  ? PlanoraColors.accentSoft
                                  : PlanoraColors.surfaceSecondary,
                              borderColor: selected
                                  ? PlanoraColors.accentBorder
                                  : PlanoraColors.border,
                              padding: const EdgeInsets.all(12),
                              onTap: () => setState(() {
                                _activeConversationId = item.id;
                                _errorMessage = null;
                              }),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: PlanoraTypography.titleSmall,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${destLabel != null ? "${destLabel.toUpperCase()} · " : ""}${item.messages.length} MSG',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PlanoraTypography.monoTag
                                              .copyWith(
                                            color: PlanoraColors.inkMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  InkWell(
                                    borderRadius: PlanoraRadii.tagBorder,
                                    onTap: () => _deleteConversation(item),
                                    child: const Padding(
                                      padding: EdgeInsets.all(4),
                                      child: Icon(
                                        LucideIcons.trash2,
                                        size: 14,
                                        color: PlanoraColors.inkMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          Expanded(child: chatWorkspace),
        ],
      );
    }

    return chatWorkspace;
  }
}

/// Clean Welcome Empty State shown for new users and when clicking New Conversation.
class _AskAiEmptyState extends StatelessWidget {
  const _AskAiEmptyState({required this.onPlanMyTrip});

  final VoidCallback onPlanMyTrip;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(PlanoraSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: PlanoraCard(
            padding: const EdgeInsets.all(PlanoraSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: PlanoraColors.accentSoft,
                    borderRadius: PlanoraRadii.mdBorder,
                    border: Border.all(color: PlanoraColors.accentBorder),
                  ),
                  child: const Icon(
                    LucideIcons.compass,
                    size: 24,
                    color: PlanoraColors.accentInk,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Where would you like to go?',
                  textAlign: TextAlign.center,
                  style: PlanoraTypography.headlineLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  'I can help you discover travel inspiration, nearby attractions, exciting activities, and personalized itineraries.',
                  textAlign: TextAlign.center,
                  style: PlanoraTypography.bodyMedium.copyWith(
                    color: PlanoraColors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 20),
                PlanoraButton(
                  label: 'Plan My Trip',
                  icon: LucideIcons.sparkles,
                  variant: PlanoraButtonVariant.accent,
                  onPressed: onPlanMyTrip,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Real-time Backend Processing Motion Card with Animated Dots & Cancel Button.
class _AiLiveProgressCard extends StatefulWidget {
  const _AiLiveProgressCard({
    required this.message,
    required this.status,
    required this.reduceMotion,
    required this.onCancel,
  });

  final String message;
  final String status;
  final bool reduceMotion;
  final VoidCallback onCancel;

  @override
  State<_AiLiveProgressCard> createState() => _AiLiveProgressCardState();
}

class _AiLiveProgressCardState extends State<_AiLiveProgressCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (!widget.reduceMotion) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PlanoraCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (widget.reduceMotion)
                const Icon(
                  LucideIcons.loaderCircle,
                  size: 16,
                  color: PlanoraColors.accentInk,
                )
              else
                AnimatedBuilder(
                  animation: _controller,
                  builder: (_, _) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(3, (i) {
                        final phase = (_controller.value + i * 0.25) % 1.0;
                        final opacity = (0.3 + 0.7 * (1 - (phase - 0.5).abs() * 2))
                            .clamp(0.25, 1.0);
                        return Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            color: PlanoraColors.accent.withValues(alpha: opacity),
                            shape: BoxShape.circle,
                          ),
                        );
                      }),
                    );
                  },
                ),
              const SizedBox(width: 8),
              Expanded(
                child: AnimatedSwitcher(
                  duration: widget.reduceMotion
                      ? Duration.zero
                      : PlanoraDurations.fast,
                  child: Text(
                    widget.message,
                    key: ValueKey(widget.message),
                    style: PlanoraTypography.titleSmall,
                  ),
                ),
              ),
              PlanoraButton(
                label: 'Cancel',
                variant: PlanoraButtonVariant.ghost,
                compact: true,
                onPressed: widget.onCancel,
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: PlanoraRadii.tagBorder,
            child: LinearProgressIndicator(
              minHeight: 3,
              backgroundColor: PlanoraColors.surfaceSecondary,
              color: PlanoraColors.accent,
              value: widget.reduceMotion ? 0.5 : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _UserMessageBubble extends StatelessWidget {
  const _UserMessageBubble({required this.message});

  final AiChatMessage message;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: const BoxDecoration(
            color: PlanoraColors.ctaDark,
            borderRadius: PlanoraRadii.cardBorder,
          ),
          child: Text(
            message.text,
            style: PlanoraTypography.bodyMedium.copyWith(
              color: PlanoraColors.ctaDarkInk,
            ),
          ),
        ),
      ),
    );
  }
}

class _AssistantMessageCard extends StatelessWidget {
  const _AssistantMessageCard({
    required this.message,
    required this.planningState,
    required this.showInteractiveControls,
    required this.isBuildingTrip,
    required this.onSuggestionTap,
    required this.onStructuredReply,
    required this.onBuildItinerary,
  });

  final AiChatMessage message;
  final TravelPlanningState planningState;
  final bool showInteractiveControls;
  final bool isBuildingTrip;
  final ValueChanged<String> onSuggestionTap;
  final void Function(String promptText, Map<String, dynamic> selection)
      onStructuredReply;
  final ValueChanged<AiRouteCard> onBuildItinerary;

  @override
  Widget build(BuildContext context) {
    final provider = message.provider ?? '';
    final (String, PlanoraTagTone) providerBadge = provider.startsWith('groq')
        ? ('GROQ FALLBACK', PlanoraTagTone.ochre)
        : provider == 'mock-ai'
            ? ('MOCK AI', PlanoraTagTone.ochre)
            : provider == 'offline-demo'
                ? ('OFFLINE DEMO', PlanoraTagTone.ochre)
                : provider == 'planning-engine'
                    ? ('PLANNING ASSISTANT', PlanoraTagTone.neutral)
                    : provider == 'cache'
                        ? ('CACHED', PlanoraTagTone.sage)
                        : ('GEMINI AI', PlanoraTagTone.sage);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlanoraCard(
          padding: const EdgeInsets.all(PlanoraSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    LucideIcons.sparkles,
                    size: 15,
                    color: PlanoraColors.accentInk,
                  ),
                  const SizedBox(width: 6),
                  Text('PLANORA ASSISTANT', style: PlanoraTypography.monoKicker),
                  const Spacer(),
                  if (message.provider != null)
                    PlanoraStatusTag(
                      label: providerBadge.$1,
                      tone: providerBadge.$2,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(message.text, style: PlanoraTypography.bodyMedium),
            ],
          ),
        ),

        // Interactive Inline Selectors (Never forced — user can also type naturally)
        if (showInteractiveControls && message.uiAction == 'DATE_MODE_SELECTOR') ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PlanoraButton(
                label: 'Specific Dates',
                icon: LucideIcons.calendarRange,
                variant: PlanoraButtonVariant.secondary,
                compact: true,
                onPressed: () => onStructuredReply(
                  'Specific Dates',
                  {'travelDateMode': 'SPECIFIC_DATES'},
                ),
              ),
              PlanoraButton(
                label: 'Flexible Duration',
                icon: LucideIcons.clock,
                variant: PlanoraButtonVariant.softAccent,
                compact: true,
                onPressed: () => onStructuredReply(
                  'Flexible Duration',
                  {'travelDateMode': 'FLEXIBLE_DURATION'},
                ),
              ),
            ],
          ),
        ],

        if (showInteractiveControls &&
            message.uiAction == 'SPECIFIC_DATE_RANGE_PICKER') ...[
          const SizedBox(height: 10),
          _InlineDateRangePickerCard(
            onConfirm: (startYmd, endYmd, days) => onStructuredReply(
              'From $startYmd to $endYmd ($days ${days == 1 ? "day" : "days"})',
              {
                'travelDateMode': 'SPECIFIC_DATES',
                'startDate': startYmd,
                'endDate': endYmd,
                'tripDuration': days,
              },
            ),
          ),
        ],

        if (showInteractiveControls &&
            message.uiAction == 'FLEXIBLE_DURATION_SELECTOR') ...[
          const SizedBox(height: 10),
          _InlineFlexibleDurationCard(
            initialDays: planningState.tripDuration ?? 5,
            onConfirm: (days) => onStructuredReply(
              '$days ${days == 1 ? "day" : "days"}',
              {
                'travelDateMode': 'FLEXIBLE_DURATION',
                'tripDuration': days,
              },
            ),
          ),
        ],

        if (showInteractiveControls &&
            message.uiAction == 'TRAVEL_INTERESTS_SELECTOR') ...[
          const SizedBox(height: 10),
          _InlineInterestChipsCard(
            initialSelected: planningState.travelInterests,
            onConfirm: (selected) => onStructuredReply(
              selected.join(', '),
              {'travelInterests': selected},
            ),
          ),
        ],

        if (showInteractiveControls &&
            message.uiAction == 'BUDGET_TYPE_SELECTOR') ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PlanoraButton(
                label: 'Per Person',
                variant: PlanoraButtonVariant.softAccent,
                compact: true,
                onPressed: () => onStructuredReply(
                  'Per Person',
                  {'budgetType': 'PER_PERSON'},
                ),
              ),
              PlanoraButton(
                label: 'Total Group Budget',
                variant: PlanoraButtonVariant.secondary,
                compact: true,
                onPressed: () => onStructuredReply(
                  'Total Group Budget',
                  {'budgetType': 'TOTAL_GROUP'},
                ),
              ),
            ],
          ),
        ],

        if (showInteractiveControls &&
            message.uiAction == 'CURRENCY_CONFIRM_SELECTOR') ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: (message.currencyOptions.isNotEmpty
                    ? message.currencyOptions
                    : const ['USD', 'MYR', 'SGD', 'JPY', 'EUR', 'GBP'])
                .map((code) {
              return ActionChip(
                label: Text(code, style: PlanoraTypography.monoTag),
                backgroundColor: PlanoraColors.surface,
                side: const BorderSide(color: PlanoraColors.borderStrong),
                onPressed: () => onStructuredReply(
                  code,
                  {'budgetCurrency': code},
                ),
              );
            }).toList(),
          ),
        ],

        // 2-Part Search Options & Scheduling Confirmation Card (Existing Trip Plans)
        if (showInteractiveControls &&
            message.uiAction == 'TRIP_SEARCH_OPTIONS') ...[
          const SizedBox(height: 10),
          _TripSearchOptionsCard(
            tripDays: planningState.tripDuration ?? 3,
            experienceOptions: message.experienceOptions,
            onSkip: () => onStructuredReply(
              'Skip for now',
              {'tripSearchAction': 'SKIP'},
            ),
            onConfirm: (selectedExperiences, actionMode, actionLabel) {
              final expSummary = selectedExperiences.isEmpty
                  ? 'All recommended experiences'
                  : selectedExperiences.join(', ');
              onStructuredReply(
                'Experiences: $expSummary\nPlan action: $actionLabel',
                {
                  'tripSearchAction': actionMode,
                  'selectedExperiences': selectedExperiences,
                },
              );
            },
          ),
        ],

        // Grounded Structured Route Card
        if (message.routeCard != null) ...[
          const SizedBox(height: 10),
          _StructuredRouteCard(
            card: message.routeCard!,
            linkedTripTitle: planningState.linkedTripTitle,
            applyMode: message.applyMode,
            isBuilding: isBuildingTrip,
            onBuild: () => onBuildItinerary(message.routeCard!),
          ),
        ],

        // Contextual Suggestions
        if (showInteractiveControls && message.suggestions.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: message.suggestions.map((suggestion) {
              return ActionChip(
                label: Text(
                  suggestion,
                  style: PlanoraTypography.bodySmall.copyWith(
                    color: PlanoraColors.inkPrimary,
                  ),
                ),
                backgroundColor: PlanoraColors.surface,
                side: const BorderSide(color: PlanoraColors.borderStrong),
                onPressed: () => onSuggestionTap(suggestion),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

/// Interactive Inline Specific Dates Picker Card (disables past dates & > 30 days).
class _InlineDateRangePickerCard extends StatefulWidget {
  const _InlineDateRangePickerCard({required this.onConfirm});

  final void Function(String startYmd, String endYmd, int days) onConfirm;

  @override
  State<_InlineDateRangePickerCard> createState() =>
      _InlineDateRangePickerCardState();
}

class _InlineDateRangePickerCardState
    extends State<_InlineDateRangePickerCard> {
  DateTime? _start;
  DateTime? _end;
  String? _error;

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final range = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: today.add(const Duration(days: 730)),
      initialDateRange: _start != null && _end != null
          ? DateTimeRange(start: _start!, end: _end!)
          : DateTimeRange(
              start: today.add(const Duration(days: 7)),
              end: today.add(const Duration(days: 11)),
            ),
    );
    if (range == null || !mounted) return;
    final days = range.end.difference(range.start).inDays + 1;
    if (days > 30) {
      setState(() {
        _error = 'Trips can be up to 30 days long ($days days selected).';
      });
      return;
    }
    setState(() {
      _start = range.start;
      _end = range.end;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('yyyy-MM-dd');
    final displayFmt = DateFormat('d MMM yyyy');
    final days = _start != null && _end != null
        ? _end!.difference(_start!).inDays + 1
        : null;

    return PlanoraCard(
      padding: const EdgeInsets.all(14),
      borderColor: PlanoraColors.accentBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('SPECIFIC TRAVEL DATES', style: PlanoraTypography.monoKicker),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _start != null && _end != null
                      ? '${displayFmt.format(_start!)} – ${displayFmt.format(_end!)} ($days ${days == 1 ? "day" : "days"})'
                      : 'Choose start and end dates (1–30 days)',
                  style: PlanoraTypography.titleSmall,
                ),
              ),
              PlanoraButton(
                label: _start == null ? 'Select Dates' : 'Change',
                icon: LucideIcons.calendar,
                variant: PlanoraButtonVariant.secondary,
                compact: true,
                onPressed: _pickRange,
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(
              _error!,
              style: PlanoraTypography.bodySmall.copyWith(
                color: PlanoraColors.danger,
              ),
            ),
          ],
          if (_start != null && _end != null && days != null) ...[
            const SizedBox(height: 10),
            PlanoraButton(
              label: 'Confirm ($days ${days == 1 ? "day" : "days"})',
              icon: LucideIcons.check,
              variant: PlanoraButtonVariant.accent,
              compact: true,
              onPressed: () => widget.onConfirm(
                fmt.format(_start!),
                fmt.format(_end!),
                days,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Interactive Inline Flexible Duration Selector Card (1–30 days Slider + Stepper).
class _InlineFlexibleDurationCard extends StatefulWidget {
  const _InlineFlexibleDurationCard({
    required this.initialDays,
    required this.onConfirm,
  });

  final int initialDays;
  final ValueChanged<int> onConfirm;

  @override
  State<_InlineFlexibleDurationCard> createState() =>
      _InlineFlexibleDurationCardState();
}

class _InlineFlexibleDurationCardState
    extends State<_InlineFlexibleDurationCard> {
  late int _days;

  @override
  void initState() {
    super.initState();
    _days = widget.initialDays.clamp(1, 30);
  }

  @override
  Widget build(BuildContext context) {
    return PlanoraCard(
      padding: const EdgeInsets.all(14),
      borderColor: PlanoraColors.accentBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('FLEXIBLE DURATION', style: PlanoraTypography.monoKicker),
              PlanoraStatusTag(
                label: '$_days ${_days == 1 ? "day" : "days"}',
                tone: PlanoraTagTone.coral,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                tooltip: 'Decrease days',
                icon: const Icon(LucideIcons.minus, size: 16),
                onPressed: _days > 1 ? () => setState(() => _days -= 1) : null,
              ),
              Expanded(
                child: Slider(
                  min: 1,
                  max: 30,
                  divisions: 29,
                  value: _days.toDouble(),
                  activeColor: PlanoraColors.accent,
                  onChanged: (v) => setState(() => _days = v.round()),
                ),
              ),
              IconButton(
                tooltip: 'Increase days',
                icon: const Icon(LucideIcons.plus, size: 16),
                onPressed: _days < 30 ? () => setState(() => _days += 1) : null,
              ),
            ],
          ),
          const SizedBox(height: 4),
          PlanoraButton(
            label: 'Confirm $_days ${_days == 1 ? "day" : "days"}',
            icon: LucideIcons.check,
            variant: PlanoraButtonVariant.accent,
            compact: true,
            onPressed: () => widget.onConfirm(_days),
          ),
        ],
      ),
    );
  }
}

/// Interactive Inline Multi-Select Travel Interests Chips Card (Exact 5 Categories).
class _InlineInterestChipsCard extends StatefulWidget {
  const _InlineInterestChipsCard({
    required this.initialSelected,
    required this.onConfirm,
  });

  final List<String> initialSelected;
  final ValueChanged<List<String>> onConfirm;

  @override
  State<_InlineInterestChipsCard> createState() =>
      _InlineInterestChipsCardState();
}

class _InlineInterestChipsCardState extends State<_InlineInterestChipsCard> {
  late final Set<String> _selected;

  @override
  void initState() {
    super.initState();
    _selected = Set<String>.from(widget.initialSelected);
  }

  @override
  Widget build(BuildContext context) {
    return PlanoraCard(
      padding: const EdgeInsets.all(14),
      borderColor: PlanoraColors.accentBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('SELECT TRAVEL INTERESTS', style: PlanoraTypography.monoKicker),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kTravelInterestCategories.map((cat) {
              final active = _selected.contains(cat);
              return FilterChip(
                label: Text(cat),
                selected: active,
                selectedColor: PlanoraColors.accentSoft,
                checkmarkColor: PlanoraColors.accentInk,
                backgroundColor: PlanoraColors.surfaceSecondary,
                side: BorderSide(
                  color: active
                      ? PlanoraColors.accentBorder
                      : PlanoraColors.borderStrong,
                ),
                onSelected: (v) {
                  setState(() {
                    if (v) {
                      _selected.add(cat);
                    } else {
                      _selected.remove(cat);
                    }
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          PlanoraButton(
            label: 'Confirm Interests',
            icon: LucideIcons.check,
            variant: PlanoraButtonVariant.accent,
            compact: true,
            onPressed: _selected.isEmpty
                ? null
                : () => widget.onConfirm(_selected.toList()),
          ),
        ],
      ),
    );
  }
}

class _StructuredRouteCard extends StatelessWidget {
  const _StructuredRouteCard({
    required this.card,
    this.linkedTripTitle,
    this.applyMode = 'NEW_TRIP',
    required this.isBuilding,
    required this.onBuild,
  });

  final AiRouteCard card;
  final String? linkedTripTitle;
  final String applyMode;
  final bool isBuilding;
  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    final summary = card.budgetSummary;

    return PlanoraCard(
      borderColor: PlanoraColors.accentBorder,
      padding: const EdgeInsets.all(PlanoraSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.dateBadgeLabel,
                      style: PlanoraTypography.monoKicker.copyWith(
                        color: PlanoraColors.accentInk,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(card.title, style: PlanoraTypography.headlineMedium),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              PlanoraStatusTag(
                label: 'EST. ${card.formattedBudget}',
                tone: PlanoraTagTone.coral,
              ),
            ],
          ),

          if (card.highlights.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: card.highlights
                  .map(
                    (h) => PlanoraStatusTag(
                      label: h,
                      tone: PlanoraTagTone.neutral,
                    ),
                  )
                  .toList(),
            ),
          ],

          // Smart Currency & Budget Summary (Original + Destination + Remaining + Estimate label)
          if (summary != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: PlanoraColors.surfaceSecondary,
                borderRadius: PlanoraRadii.mdBorder,
                border: Border.all(color: PlanoraColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'BUDGET ESTIMATE (${summary.budgetType == "PER_PERSON" ? "PER PERSON" : "TOTAL GROUP"})',
                        style: PlanoraTypography.monoTag.copyWith(
                          color: PlanoraColors.inkSecondary,
                        ),
                      ),
                      const PlanoraStatusTag(
                        label: 'ESTIMATE ONLY',
                        tone: PlanoraTagTone.neutral,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Budget: ${summary.userBudgetCurrency} ${summary.userBudgetAmount.toStringAsFixed(0)} · Est. Spend: ${summary.destinationCurrency} ${(summary.estimatedTotalDestinationMinor / 100.0).toStringAsFixed(0)} (${summary.userBudgetCurrency} ${(summary.estimatedTotalUserCurrencyMinor / 100.0).toStringAsFixed(0)})',
                    style: PlanoraTypography.titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Remaining: ${summary.userBudgetCurrency} ${(summary.remainingUserCurrencyMinor / 100.0).toStringAsFixed(0)} · FX via ${summary.exchangeRateProvider}',
                    style: PlanoraTypography.bodySmall,
                  ),
                ],
              ),
            ),
          ],

          if (card.weatherNotice != null) ...[
            const SizedBox(height: 8),
            Text(
              card.weatherNotice!,
              style: PlanoraTypography.bodySmall.copyWith(
                color: PlanoraColors.inkSecondary,
              ),
            ),
          ],

          if (card.dateFlexibilityNote != null) ...[
            const SizedBox(height: 8),
            Text(
              card.dateFlexibilityNote!,
              style: PlanoraTypography.bodySmall.copyWith(
                color: PlanoraColors.ochreInk,
              ),
            ),
          ],

          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),

          ...card.stops.take(8).map((stop) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 78,
                    child: Text(
                      stop.dayIndex == 0
                          ? 'Unscheduled'
                          : 'Day ${stop.dayIndex} · ${stop.startTime}',
                      style: PlanoraTypography.monoTag.copyWith(
                        color: PlanoraColors.inkSecondary,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                stop.title,
                                style: PlanoraTypography.titleSmall,
                              ),
                            ),
                            if (stop.requiresAdvanceBooking)
                              const PlanoraStatusTag(
                                label: 'BOOK AHEAD',
                                tone: PlanoraTagTone.ochre,
                              ),
                          ],
                        ),
                        if (stop.note.isNotEmpty)
                          Text(
                            stop.note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.bodySmall,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
          if (card.stops.length > 8)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '+ ${card.stops.length - 8} more stops included in full itinerary',
                style: PlanoraTypography.bodySmall,
              ),
            ),
          const SizedBox(height: 6),
          PlanoraButton(
            key: const ValueKey('ai-route-apply-btn'),
            label: linkedTripTitle != null
                ? (applyMode == 'CHECKLIST'
                    ? 'Add ${card.stops.length} Ideas to Unscheduled'
                    : 'Add ${card.stops.length} Activities to "$linkedTripTitle"')
                : 'Save to Plans (${card.stops.length} Stops)',
            icon: LucideIcons.route,
            variant: PlanoraButtonVariant.accent,
            fullWidth: true,
            isLoading: isBuilding,
            onPressed: isBuilding ? null : onBuild,
          ),
        ],
      ),
    );
  }
}

/// Interactive 2-Part Confirmation Card displayed after AI searches recommendations
/// for an existing Trip Plan (matching reference `After ask for help to search_display these options.jpeg`):
/// 1. Multi-select preferred experience categories
/// 2. Single-select scheduling action (Schedule / Unscheduled Checklist / Recommend Only)
/// 3. Skip & Confirm buttons
class _TripSearchOptionsCard extends StatefulWidget {
  const _TripSearchOptionsCard({
    required this.tripDays,
    required this.experienceOptions,
    required this.onSkip,
    required this.onConfirm,
  });

  final int tripDays;
  final List<String> experienceOptions;
  final VoidCallback onSkip;
  final void Function(
    List<String> selectedExperiences,
    String actionMode,
    String actionLabel,
  ) onConfirm;

  @override
  State<_TripSearchOptionsCard> createState() => _TripSearchOptionsCardState();
}

class _TripSearchOptionsCardState extends State<_TripSearchOptionsCard> {
  final Set<String> _selectedExperiences = {};
  String? _selectedAction; // 'SCHEDULE' | 'CHECKLIST' | 'RECOMMEND_ONLY'

  static const _actionChoices = [
    (
      id: 'SCHEDULE',
      label: 'Schedule into my itinerary',
      icon: LucideIcons.calendarCheck,
      color: PlanoraColors.sageInk,
    ),
    (
      id: 'CHECKLIST',
      label: 'Save as an unscheduled checklist first',
      icon: LucideIcons.clipboardList,
      color: PlanoraColors.accentInk,
    ),
    (
      id: 'RECOMMEND_ONLY',
      label: 'Recommendations only, don\'t add yet',
      icon: LucideIcons.bookmark,
      color: PlanoraColors.inkSecondary,
    ),
  ];

  IconData _experienceIcon(int index) {
    return switch (index % 4) {
      0 => LucideIcons.landmark,
      1 => LucideIcons.utensils,
      2 => LucideIcons.trees,
      _ => LucideIcons.sparkles,
    };
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.experienceOptions.isNotEmpty
        ? widget.experienceOptions
        : const [
            'Signature Landmarks & Culture',
            'Local Food & Street Markets',
            'Neighborhood Walks & Hidden Gems',
            'Evening Views & Nightlife',
          ];
    final canConfirm = _selectedAction != null;

    return PlanoraCard(
      key: const ValueKey('trip-search-options-card'),
      padding: const EdgeInsets.all(PlanoraSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section 1: Multi-select experiences
          Text(
            '1. What kind of experiences would you like for this trip? (Multi-select)',
            style: PlanoraTypography.titleSmall,
          ),
          const SizedBox(height: 10),
          ...options.asMap().entries.map((entry) {
            final idx = entry.key;
            final label = entry.value;
            final selected = _selectedExperiences.contains(label);
            return InkWell(
              key: ValueKey('trip-exp-opt-$idx'),
              borderRadius: PlanoraRadii.smBorder,
              onTap: () => setState(() {
                if (selected) {
                  _selectedExperiences.remove(label);
                } else {
                  _selectedExperiences.add(label);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: selected
                            ? PlanoraColors.accentSoft
                            : PlanoraColors.surfaceSecondary,
                        borderRadius: PlanoraRadii.smBorder,
                      ),
                      child: Icon(
                        _experienceIcon(idx),
                        size: 15,
                        color: selected
                            ? PlanoraColors.accentInk
                            : PlanoraColors.inkSecondary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        style: PlanoraTypography.bodyMedium.copyWith(
                          color: PlanoraColors.inkPrimary,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected
                            ? PlanoraColors.ctaDark
                            : Colors.transparent,
                        border: Border.all(
                          color: selected
                              ? PlanoraColors.ctaDark
                              : PlanoraColors.borderStrong,
                          width: 1.5,
                        ),
                      ),
                      child: selected
                          ? const Icon(
                              LucideIcons.check,
                              size: 13,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            );
          }),

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1),
          ),

          // Section 2: Single-select scheduling action
          Text(
            '2. Would you like to add your selected activities to this ${widget.tripDays}-day itinerary?',
            style: PlanoraTypography.titleSmall,
          ),
          const SizedBox(height: 10),
          ..._actionChoices.map((choice) {
            final selected = _selectedAction == choice.id;
            return InkWell(
              key: ValueKey('trip-action-opt-${choice.id}'),
              borderRadius: PlanoraRadii.smBorder,
              onTap: () => setState(() => _selectedAction = choice.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: selected
                            ? PlanoraColors.accentSoft
                            : PlanoraColors.surfaceSecondary,
                        borderRadius: PlanoraRadii.smBorder,
                      ),
                      child: Icon(
                        choice.icon,
                        size: 15,
                        color: choice.color,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        choice.label,
                        style: PlanoraTypography.bodyMedium.copyWith(
                          color: PlanoraColors.inkPrimary,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected
                              ? PlanoraColors.ctaDark
                              : PlanoraColors.borderStrong,
                          width: 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: selected
                          ? Container(
                              width: 11,
                              height: 11,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: PlanoraColors.ctaDark,
                              ),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            );
          }),

          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              PlanoraButton(
                key: const ValueKey('trip-search-skip-btn'),
                label: 'Skip',
                variant: PlanoraButtonVariant.ghost,
                compact: true,
                onPressed: widget.onSkip,
              ),
              const SizedBox(width: 8),
              PlanoraButton(
                key: const ValueKey('trip-search-confirm-btn'),
                label: 'Confirm',
                variant: PlanoraButtonVariant.primary,
                compact: true,
                onPressed: canConfirm
                    ? () {
                        final matched = _actionChoices.firstWhere(
                          (c) => c.id == _selectedAction,
                        );
                        widget.onConfirm(
                          _selectedExperiences.toList(),
                          matched.id,
                          matched.label,
                        );
                      }
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
