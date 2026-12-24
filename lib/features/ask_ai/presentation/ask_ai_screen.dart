import 'dart:async';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/network/planora_api_client.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_assets.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/utils/planora_image_picker.dart';
import '../../../core/widgets/animated_navigation_arrow.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_duration_picker.dart';
import '../../../core/widgets/planora_image_source_sheet.dart';
import '../../../core/widgets/planora_pricing_row.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../../core/widgets/streaming_text.dart';
import '../../itinerary/data/geo_weather_repository.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../../profile/domain/user_profile.dart';
import '../data/ask_ai_repository.dart';
import 'widgets/ask_ai_preference_cards.dart';
import 'widgets/phase4_ai_modals.dart';
import 'widgets/trip_overview_budget_card.dart';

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

  /// Tracks message IDs that have already completed streaming playback across
  /// tab/page switches so completed AI replies never replay when revisiting.
  static final Set<String> _completedStreamMessageIds = <String>{};

  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();

  String? _boundUid;
  String? _activeConversationId;
  String? _openSwipeConversationId;
  AiConversation? _optimisticConv;
  TravelTaste? _freshSavedTaste;
  PickedImageData? _attachedImage;
  PickedImageData? _lastFailedImage;
  final Map<String, Uint8List> _localImageBytesByMessageId = {};
  final Set<String> _pendingStreamMessageIds = <String>{};
  final Set<String> _justFinishedStreamIds = <String>{};
  bool _userScrolledUp = false;
  bool _isSending = false;
  bool _isBuildingTrip = false;
  final Map<String, String> _savedTripIdByCardKey = {};
  final Map<String, String> _saveOperationIdByCardKey = {};
  final Set<String> _inFlightSaveCardKeys = <String>{};
  final Map<String, Set<String>> _locallyAddedStopKeysByTrip = {};
  final Map<String, Set<String>> _checkingPriceStopKeysByMessageId = {};
  final Map<String, Map<int, PlacePricing>> _hydratedStopPricingByMessageId =
      {};
  final Map<String, AiBudgetSummary> _hydratedBudgetSummaryByMessageId = {};
  final Map<String, CancelToken> _pricingCancelTokensByMessageId = {};
  AiProgressUpdate? _liveProgress;
  String? _errorMessage;
  String? _lastFailedPrompt;
  Map<String, dynamic>? _lastFailedStructuredSelection;
  CancelToken? _activeCancelToken;

  @override
  void initState() {
    super.initState();
    _boundUid = ref.read(authStateProvider).value?.uid;
    _scrollCtrl.addListener(_onScrollPositionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _consumePendingTripContext();
      _consumePendingPrompt();
    });
  }

  @override
  void dispose() {
    // Mark any in-flight frontend streaming replies as completed so navigating
    // away and returning never replays them.
    _completedStreamMessageIds.addAll(_pendingStreamMessageIds);
    _pendingStreamMessageIds.clear();
    _activeCancelToken?.cancel('Screen disposed');
    for (final token in _pricingCancelTokensByMessageId.values) {
      token.cancel('Screen disposed');
    }
    _pricingCancelTokensByMessageId.clear();
    _scrollCtrl.removeListener(_onScrollPositionChanged);
    _inputCtrl.dispose();
    _inputFocusNode.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScrollPositionChanged() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final distanceFromBottom = pos.maxScrollExtent - pos.pixels;
    if (distanceFromBottom > 72.0 && !_userScrolledUp) {
      _userScrolledUp = true;
    } else if (distanceFromBottom <= 36.0 && _userScrolledUp) {
      _userScrolledUp = false;
    }
  }

  void _enqueueStreamingForMessage(String messageId) {
    if (messageId.isEmpty || _completedStreamMessageIds.contains(messageId)) {
      return;
    }
    _pendingStreamMessageIds.add(messageId);
  }

  void _markMessageStreamCompleted(String messageId) {
    final wasPending = _pendingStreamMessageIds.remove(messageId);
    _completedStreamMessageIds.add(messageId);
    if (wasPending && mounted) {
      setState(() {
        _justFinishedStreamIds.add(messageId);
      });
      _scrollToBottom();
    }
  }

  void _resetLocalStateForUser(String? newUid) {
    _activeCancelToken?.cancel('User switched or signed out');
    _activeCancelToken = null;
    for (final token in _pricingCancelTokensByMessageId.values) {
      token.cancel('User switched or signed out');
    }
    _pricingCancelTokensByMessageId.clear();
    _checkingPriceStopKeysByMessageId.clear();
    _hydratedStopPricingByMessageId.clear();
    _hydratedBudgetSummaryByMessageId.clear();
    _boundUid = newUid;
    _activeConversationId = null;
    _optimisticConv = null;
    _freshSavedTaste = null;
    _attachedImage = null;
    _lastFailedImage = null;
    _localImageBytesByMessageId.clear();
    _pendingStreamMessageIds.clear();
    _justFinishedStreamIds.clear();
    _userScrolledUp = false;
    _lastFailedPrompt = null;
    _lastFailedStructuredSelection = null;
    _isSending = false;
    _isBuildingTrip = false;
    _savedTripIdByCardKey.clear();
    _saveOperationIdByCardKey.clear();
    _inFlightSaveCardKeys.clear();
    _locallyAddedStopKeysByTrip.clear();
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

  bool _stringListEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  bool _tastesEqual(TravelTaste a, TravelTaste b) {
    return _stringListEquals(a.companions, b.companions) &&
        _stringListEquals(a.interests, b.interests) &&
        _stringListEquals(a.surprises, b.surprises) &&
        _stringListEquals(a.avoidances, b.avoidances) &&
        _stringListEquals(a.specialNeeds, b.specialNeeds);
  }

  /// Navigates directly to Profile → Travel Preferences, and when the user
  /// saves and returns, immediately reads the latest saved preferences from
  /// both the returned TravelTaste and Firestore (no stale cache!), updates
  /// live state, and automatically resumes the original recommendation request
  /// (or refreshes destination recommendations) while preserving all already-collected trip info.
  Future<void> _handleRefinePreferences({String? resumePrompt}) async {
    if (_isSending) return;
    final result = await context.push<Object?>('/profile/travel-taste');
    if (result == null || result == false || !mounted) return;

    TravelTaste? freshTaste = result is TravelTaste ? result : null;
    final user = ref.read(authStateProvider).value;

    // Force-refresh Riverpod profile stream + direct Firestore fetch so no stale
    // cached preferences can ever survive across navigation.
    ref.invalidate(userProfileProvider);
    if (user != null) {
      try {
        final fetched = await ref
            .read(profileRepositoryProvider)
            .fetchLatestProfile(user.uid);
        if (fetched != null) {
          freshTaste = fetched.travelTaste;
        }
      } catch (_) {
        freshTaste ??= ref.read(userProfileProvider).value?.travelTaste;
      }
    }
    freshTaste ??= ref.read(userProfileProvider).value?.travelTaste;

    if (!mounted) return;
    setState(() {
      _freshSavedTaste = freshTaste;
    });

    final effectiveResumePrompt =
        (resumePrompt != null && resumePrompt.trim().isNotEmpty)
            ? resumePrompt.trim()
            : 'I updated my Travel Preferences. Please refresh destination recommendations.';

    await _sendPrompt(
      promptText: effectiveResumePrompt,
      structuredSelection: const {'destinationAction': 'RECOMMEND'},
      travelTasteOverride: freshTaste,
    );
  }

  Future<void> _openAttachmentMenu() async {
    if (_isSending) return;
    try {
      final picked = await showPlanoraImageSourceSheet(
        context,
        title: 'Attach Photo',
        subtitle: 'Choose a photo from your library or take a new photo.',
      );
      if (picked == null || !mounted) return;
      final validationErr = PlanoraImagePicker.validateImage(picked);
      if (validationErr != null) {
        setState(() => _errorMessage = validationErr);
        return;
      }
      // Show preview above message bar without auto-filling, auto-sending,
      // or forcing programmatic focus (prevents iOS Safari viewport zoom/shift).
      setState(() {
        _attachedImage = picked;
        _errorMessage = null;
      });
    } on PlanoraCameraException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _sendPrompt({
    String? promptText,
    PickedImageData? imageOverride,
    Map<String, dynamic>? structuredSelection,
    TravelTaste? travelTasteOverride,
    bool isRetry = false,
  }) async {
    final text = (promptText ?? _inputCtrl.text).trim();
    final imageToSend = imageOverride ?? (promptText == null ? _attachedImage : null);
    if ((text.isEmpty && imageToSend == null) || _isSending) return;

    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    if (promptText == null) {
      _inputCtrl.clear();
      _attachedImage = null;
    }

    final convRepo = ref.read(aiConversationRepositoryProvider);
    final existingList = ref.read(aiConversationsStreamProvider).value ?? const [];
    final existingConv = _resolveActiveConversation(existingList);

    // Create a conversation ID ONLY once the user actually sends their first message!
    final convId = existingConv?.id ??
        'conv-${DateTime.now().microsecondsSinceEpoch}';
    final initialState = existingConv?.planningState ??
        TravelPlanningState.empty(conversationId: convId, userId: user.uid);

    final titleSeed = text.isNotEmpty ? text : 'Photo Inquiry';
    final title = existingConv != null
        ? existingConv.title
        : (titleSeed.length > 42 ? '${titleSeed.substring(0, 42)}...' : titleSeed);

    final baseConv = existingConv ??
        AiConversation(
          id: convId,
          userId: user.uid,
          title: title,
          planningState: initialState,
          messages: const [],
          updatedAt: DateTime.now(),
        );

    final newUserMessageId = 'user-${DateTime.now().microsecondsSinceEpoch}';
    final existingLastUserMsg = (isRetry && baseConv.messages.isNotEmpty)
        ? baseConv.messages.lastWhere(
            (m) => m.isUser,
            orElse: () => baseConv.messages.last,
          )
        : null;
    final targetUserMessageId = existingLastUserMsg?.id ?? newUserMessageId;
    if (imageToSend != null) {
      _localImageBytesByMessageId[targetUserMessageId] = imageToSend.bytes;
    }

    final workingConv = isRetry && baseConv.messages.isNotEmpty
        ? baseConv.copyWith(updatedAt: DateTime.now())
        : baseConv.copyWith(
            updatedAt: DateTime.now(),
            messages: [
              ...baseConv.messages,
              AiChatMessage(
                id: newUserMessageId,
                role: 'user',
                text: text,
                createdAt: DateTime.now(),
                localImageBytes: imageToSend?.bytes,
              ),
            ],
          );

    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    setState(() {
      _activeConversationId = convId;
      _optimisticConv = workingConv;
      _userScrolledUp = false;
      _isSending = true;
      _errorMessage = null;
      _lastFailedPrompt = null;
      _lastFailedImage = null;
      _lastFailedStructuredSelection = null;
      _liveProgress = AiProgressUpdate(
        status: imageToSend != null ? 'ANALYZING_IMAGE' : 'VALIDATING_INPUT',
        message: imageToSend != null
            ? 'Analyzing your photo...'
            : 'Understanding your request...',
      );
    });

    await convRepo.saveConversation(user.uid, workingConv);
    _scrollToBottom(force: true);

    try {
      // ── Multimodal Image + Optional Text Flow (Photo Translate & Gallery Upload) ──
      if (imageToSend != null) {
        final phase4Repo = ref.read(phase4ToolsRepositoryProvider);

        final existingUploadedUrl = existingLastUserMsg?.imageUrl?.trim();
        String? uploadedUrl =
            (existingUploadedUrl != null && existingUploadedUrl.isNotEmpty)
                ? existingUploadedUrl
                : null;
        if (uploadedUrl == null) {
          if (mounted) {
            setState(() {
              _liveProgress = const AiProgressUpdate(
                status: 'UPLOADING_IMAGE',
                message: 'Uploading image securely...',
              );
            });
          }
          uploadedUrl = await phase4Repo.uploadImageToCloudinary(
            imageToSend,
            folder: 'menus',
          );
          if (!mounted || cancelToken.isCancelled) return;
        }

        // Persist Cloudinary imageUrl onto the user bubble BEFORE vision call
        // so the sent photo remains visible in chat history even if vision fails.
        var convWithPhotoUrl = workingConv;
        if (uploadedUrl != null && uploadedUrl.isNotEmpty) {
          convWithPhotoUrl = workingConv.copyWith(
            messages: workingConv.messages
                .map(
                  (m) => m.id == targetUserMessageId
                      ? AiChatMessage(
                          id: m.id,
                          role: m.role,
                          text: m.text,
                          createdAt: m.createdAt,
                          imageUrl: uploadedUrl,
                          localImageBytes: m.localImageBytes ??
                              _localImageBytesByMessageId[m.id],
                        )
                      : m,
                )
                .toList(),
          );
          _optimisticConv = convWithPhotoUrl;
          await convRepo.saveConversation(user.uid, convWithPhotoUrl);
        }

        if (mounted) {
          setState(() {
            _liveProgress = const AiProgressUpdate(
              status: 'ANALYZING_IMAGE',
              message: 'Analyzing image with Planora Vision...',
            );
          });
        }

        final destContext = workingConv.planningState.destination;
        final visionRes = await phase4Repo.analyzeImageChat(
          imageToSend,
          prompt: text.isEmpty ? null : text,
          conversationContext: destContext != null && destContext.isNotEmpty
              ? 'Current trip destination: $destContext'
              : null,
          cancelToken: cancelToken,
        );
        if (!mounted || cancelToken.isCancelled) return;

        final assistantMsg = AiChatMessage(
          id: 'ai-vision-${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          text: visionRes.reply,
          createdAt: DateTime.now(),
          suggestions: visionRes.suggestions,
          provider: visionRes.provider,
        );

        _enqueueStreamingForMessage(assistantMsg.id);
        final completedConv = convWithPhotoUrl.copyWith(
          updatedAt: DateTime.now(),
          messages: [...convWithPhotoUrl.messages, assistantMsg],
        );
        _optimisticConv = completedConv;
        await convRepo.saveConversation(user.uid, completedConv);
        return;
      }
      final profile = ref.read(userProfileProvider).value;
      final effectiveTravelTaste =
          travelTasteOverride ?? _freshSavedTaste ?? profile?.travelTaste;
      final aiRepo = ref.read(askAiRepositoryProvider);
      final linkedTripId = workingConv.planningState.linkedTripId;
      final tripSearchAction =
          structuredSelection?['tripSearchAction'] as String?;

      // Find the most recent generated route card in this conversation so
      // post-itinerary follow-ups (pacing, transport, edits) have full context.
      AiRouteCard? latestRouteCard;
      for (final msg in workingConv.messages.reversed) {
        if (msg.routeCard != null) {
          latestRouteCard = msg.routeCard;
          break;
        }
      }

      // ── Existing Trip Plan Flow (Images 2–5) ──
      // 1) Initial discovery/search request on a linked Trip Plan: search real
      //    places for this trip's destination and show the 2-part confirmation card.
      if (linkedTripId != null &&
          tripSearchAction == null &&
          latestRouteCard == null) {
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

        _enqueueStreamingForMessage(searchMsg.id);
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
        _enqueueStreamingForMessage(replyMsg.id);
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
        travelTaste: effectiveTravelTaste,
        history: workingConv.messages,
        structuredSelection:
            tripSearchAction != null ? null : structuredSelection,
        currentRouteCard: latestRouteCard,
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
          pacingNote: finalRouteCard.pacingNote,
          pricingStatus: finalRouteCard.pricingStatus,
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
                  imageUrl: s.imageUrl,
                  pricing: s.pricing,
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
        experienceOptions: result.message.experienceOptions,
        prefillHint: result.message.prefillHint,
        destinationRecommendations: result.message.destinationRecommendations,
        attractions: result.message.attractions,
        pricingCards: result.message.pricingCards,
        sources: result.message.sources,
        intent: result.message.intent,
        responseType: result.message.responseType,
        preferencesStatus: result.message.preferencesStatus,
        pendingRequestPrompt: result.message.pendingRequestPrompt,
        applyMode: applyMode,
        routeCard: finalRouteCard,
        provider: result.message.provider,
        fallbackUsed: result.message.fallbackUsed,
      );

      _enqueueStreamingForMessage(assistantMsg.id);
      final completedConv = workingConv.copyWith(
        title: updatedTitle,
        planningState: mergedPlanningState,
        messages: [...workingConv.messages, assistantMsg],
        updatedAt: DateTime.now(),
      );

      _optimisticConv = completedConv;
      await convRepo.saveConversation(user.uid, completedConv);

      // Decoupled async DeepSeek place-based pricing hydration:
      // AI reply + itinerary stops are already rendered immediately above;
      // now resolve uncached stop prices in the background without blocking UI
      // or replaying StreamingText.
      if (assistantMsg.routeCard != null &&
          assistantMsg.routeCard!.hasPendingPricing) {
        unawaited(
          _hydrateRouteCardPricingAsync(
            uid: user.uid,
            convId: convId,
            messageId: assistantMsg.id,
            card: assistantMsg.routeCard!,
            planningState: mergedPlanningState,
            travelTaste: effectiveTravelTaste,
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted && e.code != 'GENERATION_CANCELLED') {
        setState(() {
          _errorMessage = e.message;
          _lastFailedPrompt = text;
          _lastFailedImage = imageToSend;
          _lastFailedStructuredSelection = structuredSelection;
        });
      }
    } catch (_) {
      if (mounted && !cancelToken.isCancelled) {
        setState(() {
          _errorMessage =
              'Could not reach Planora AI right now. Please check your connection and try again.';
          _lastFailedPrompt = text;
          _lastFailedImage = imageToSend;
          _lastFailedStructuredSelection = structuredSelection;
        });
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

  PlacePricing _unavailablePlacePricing() => PlacePricing(
        type: 'UNKNOWN',
        description: 'Price unavailable',
        checkedAt: DateTime.now().toUtc().toIso8601String(),
        verificationStatus: 'UNAVAILABLE',
      );

  String? _travelDateForStopDay(TravelPlanningState state, int dayIndex) {
    if (state.travelDateMode != 'SPECIFIC_DATES' ||
        state.startDate == null ||
        dayIndex <= 0) {
      return null;
    }
    final parsed = DateTime.tryParse(state.startDate!);
    if (parsed == null) return null;
    final target = parsed.add(Duration(days: dayIndex - 1));
    final y = target.year.toString().padLeft(4, '0');
    final m = target.month.toString().padLeft(2, '0');
    final d = target.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  AiChatMessage _applyHydratedPricingToMessage(AiChatMessage msg) {
    final card = msg.routeCard;
    if (card == null) return msg;
    final overrides = _hydratedStopPricingByMessageId[msg.id];
    final hydratedSummary = _hydratedBudgetSummaryByMessageId[msg.id];
    if ((overrides == null || overrides.isEmpty) && hydratedSummary == null) {
      return msg;
    }
    final updatedStops = (overrides == null || overrides.isEmpty)
        ? card.stops
        : <AiStopDraft>[
            for (int i = 0; i < card.stops.length; i++)
              overrides.containsKey(i)
                  ? card.stops[i].copyWith(pricing: overrides[i])
                  : card.stops[i],
          ];
    final stillChecking =
        _checkingPriceStopKeysByMessageId[msg.id]?.isNotEmpty ?? false;
    return msg.copyWith(
      routeCard: card.copyWith(
        pricingStatus: stillChecking ? 'PENDING' : 'COMPLETE',
        budgetSummary: hydratedSummary ?? card.budgetSummary,
        totalEstimatedBudgetMinor:
            hydratedSummary?.estimatedTotalDestinationMinor ??
                card.totalEstimatedBudgetMinor,
        stops: updatedStops,
      ),
    );
  }

  Future<void> _hydrateRouteCardPricingAsync({
    required String uid,
    required String convId,
    required String messageId,
    required AiRouteCard card,
    required TravelPlanningState planningState,
    TravelTaste? travelTaste,
  }) async {
    final pendingPlaces = <Map<String, dynamic>>[];
    final indexByKey = <String, int>{};
    final pendingKeys = <String>{};

    final hasChildren = (travelTaste?.companions
                .any((c) => RegExp(r'family|kid|child', caseSensitive: false).hasMatch(c)) ??
            false) ||
        (travelTaste?.specialNeeds
                .any((s) => RegExp(r'stroller|kid|child', caseSensitive: false).hasMatch(s)) ??
            false);

    for (int i = 0; i < card.stops.length; i++) {
      final stop = card.stops[i];
      if (stop.pricing != null) continue;
      final placeId = 'stop-$i';
      pendingKeys.add(placeId);
      indexByKey[placeId] = i;
      indexByKey[stop.title.trim().toLowerCase()] = i;
      pendingPlaces.add({
        'placeId': placeId,
        'placeName': stop.title,
        'city': card.city,
        'country': card.country,
        'category': stop.category,
        if (_travelDateForStopDay(planningState, stop.dayIndex) != null)
          'travelDate': _travelDateForStopDay(planningState, stop.dayIndex),
        'ticketType': 'adult',
        'hasChildren': hasChildren,
      });
    }

    if (pendingPlaces.isEmpty) return;

    final pricingCancelToken = CancelToken();
    _pricingCancelTokensByMessageId[messageId]?.cancel('Superseded');
    _pricingCancelTokensByMessageId[messageId] = pricingCancelToken;

    if (mounted) {
      setState(() {
        _checkingPriceStopKeysByMessageId[messageId] = Set<String>.from(pendingKeys);
      });
    }

    final resolvedByIndex = <int, PlacePricing>{};
    final aiRepo = ref.read(askAiRepositoryProvider);

    try {
      await for (final chunk in aiRepo.researchPlacePricingStream(
        places: pendingPlaces,
        cancelToken: pricingCancelToken,
      )) {
        if (!mounted || pricingCancelToken.isCancelled || _boundUid != uid) {
          return;
        }
        final newlyResolved = <int, PlacePricing>{};
        for (final entry in chunk.entries) {
          final idx = indexByKey[entry.key] ??
              indexByKey[entry.key.trim().toLowerCase()];
          if (idx != null) {
            newlyResolved[idx] = entry.value;
            resolvedByIndex[idx] = entry.value;
          }
        }
        if (newlyResolved.isEmpty) continue;

        setState(() {
          final existingMap =
              _hydratedStopPricingByMessageId.putIfAbsent(messageId, () => {});
          existingMap.addAll(newlyResolved);
          final checking = _checkingPriceStopKeysByMessageId[messageId];
          if (checking != null) {
            for (final idx in newlyResolved.keys) {
              checking.remove('stop-$idx');
            }
          }
        });
      }
    } catch (_) {
      // Fall through to finally: any unresolved stops transition cleanly to
      // "Price unavailable" without disturbing the rendered itinerary.
    } finally {
      if (_pricingCancelTokensByMessageId[messageId] == pricingCancelToken) {
        _pricingCancelTokensByMessageId.remove(messageId);
      }
      if (!pricingCancelToken.isCancelled && _boundUid == uid) {
        // Guarantee no stop remains stuck on "Checking price..."
        for (final place in pendingPlaces) {
          final key = place['placeId'] as String;
          final idx = indexByKey[key];
          if (idx != null && !resolvedByIndex.containsKey(idx)) {
            resolvedByIndex[idx] = _unavailablePlacePricing();
          }
        }

        // Recalculate authoritative backend budget summary with finalized verified pricing
        AiBudgetSummary? recalculatedSummary;
        if (card.budgetSummary != null) {
          final finalizedStops = <AiStopDraft>[
            for (int i = 0; i < card.stops.length; i++)
              resolvedByIndex.containsKey(i)
                  ? card.stops[i].copyWith(pricing: resolvedByIndex[i])
                  : card.stops[i],
          ];
          recalculatedSummary = await aiRepo.recalculateBudget(
            stops: finalizedStops,
            currentSummary: card.budgetSummary!,
            pricingStatus: 'COMPLETE',
            budgetIncludesAccommodation:
                planningState.budgetIncludesAccommodation,
            budgetIncludesFlights: planningState.budgetIncludesFlights,
          );
        }

        if (mounted) {
          setState(() {
            final existingMap = _hydratedStopPricingByMessageId.putIfAbsent(
              messageId,
              () => {},
            );
            existingMap.addAll(resolvedByIndex);
            if (recalculatedSummary != null) {
              _hydratedBudgetSummaryByMessageId[messageId] =
                  recalculatedSummary;
            }
            _checkingPriceStopKeysByMessageId.remove(messageId);
          });
        }

        // Persist the finalized hydrated pricing & recalculated budget once
        // to conversation history and sync into an already-saved trip if saved early.
        try {
          final existingList =
              ref.read(aiConversationsStreamProvider).value ??
                  const <AiConversation>[];
          AiConversation? currentConv;
          for (final c in existingList) {
            if (c.id == convId) {
              currentConv = c;
              break;
            }
          }
          currentConv ??=
              _optimisticConv?.id == convId ? _optimisticConv : null;
          if (currentConv != null) {
            final updatedMessages = currentConv.messages.map((m) {
              if (m.id != messageId || m.routeCard == null) return m;
              final rc = m.routeCard!;
              final updatedStops = <AiStopDraft>[
                for (int i = 0; i < rc.stops.length; i++)
                  resolvedByIndex.containsKey(i)
                      ? rc.stops[i].copyWith(pricing: resolvedByIndex[i])
                      : rc.stops[i],
              ];
              return m.copyWith(
                routeCard: rc.copyWith(
                  pricingStatus: 'COMPLETE',
                  budgetSummary: recalculatedSummary ?? rc.budgetSummary,
                  totalEstimatedBudgetMinor:
                      recalculatedSummary?.estimatedTotalDestinationMinor ??
                          rc.totalEstimatedBudgetMinor,
                  stops: updatedStops,
                ),
              );
            }).toList();

            final persistedConv = currentConv.copyWith(
              messages: updatedMessages,
              updatedAt: DateTime.now(),
            );
            if (_optimisticConv?.id == convId) {
              _optimisticConv = persistedConv;
            }
            await ref
                .read(aiConversationRepositoryProvider)
                .saveConversation(uid, persistedConv);
          }

          // If user already tapped "Save to Plans" while prices were checking,
          // push the verified pricing into the saved trip stops too.
          final fallbackCardKey =
              '${card.title.trim().toLowerCase()}|${card.city.trim().toLowerCase()}|${card.stops.length}';
          final savedTripId = _savedTripIdByCardKey[messageId] ??
              _savedTripIdByCardKey[fallbackCardKey];
          if (savedTripId != null && savedTripId.isNotEmpty) {
            final savedStops =
                ref.read(tripStopsProvider(savedTripId)).value ??
                    const <TripStop>[];
            final pricingByTitle = <String, PlacePricing>{
              for (final e in resolvedByIndex.entries)
                if (e.key >= 0 && e.key < card.stops.length)
                  card.stops[e.key].title.trim().toLowerCase(): e.value,
            };
            final tripRepo = ref.read(tripRepositoryProvider);
            for (final stop in savedStops) {
              final nextPricing =
                  pricingByTitle[stop.title.trim().toLowerCase()];
              if (nextPricing != null) {
                await tripRepo.updateStop(
                  savedTripId,
                  stop.copyWith(pricing: nextPricing),
                );
              }
            }
          }
        } catch (_) {
          // Best-effort persistence; in-memory UI already displays final prices.
        }
      }
    }
  }

  Future<bool> _confirmAndDeleteConversation(AiConversation conv) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
          side: BorderSide(color: PlanoraColors.border),
        ),
        title: Text(
          'Delete this conversation?',
          style: PlanoraTypography.headlineMedium.copyWith(fontSize: 18),
        ),
        content: Text(
          'This chat history will be permanently removed from Ask AI.',
          style: PlanoraTypography.bodySmall.copyWith(
            color: PlanoraColors.inkSecondary,
          ),
        ),
        actions: [
          PlanoraButton(
            key: const ValueKey('delete-conv-cancel-btn'),
            label: 'Cancel',
            variant: PlanoraButtonVariant.ghost,
            compact: true,
            onPressed: () => Navigator.of(dialogCtx).pop(false),
          ),
          FilledButton(
            key: const ValueKey('delete-conv-confirm-btn'),
            style: FilledButton.styleFrom(
              backgroundColor: PlanoraColors.danger,
              foregroundColor: Colors.white,
              shape: const RoundedRectangleBorder(
                borderRadius: PlanoraRadii.mdBorder,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    await _deleteConversation(conv);
    return true;
  }

  Future<void> _deleteConversation(AiConversation conv) async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;
    await ref.read(aiConversationRepositoryProvider).deleteConversation(
          user.uid,
          conv.id,
        );
    if (mounted) {
      setState(() {
        if (_activeConversationId == conv.id) {
          _activeConversationId = null;
          _optimisticConv = null;
        }
        if (_openSwipeConversationId == conv.id) {
          _openSwipeConversationId = null;
        }
      });
    }
  }

  String _friendlySaveError(Object err, {bool hasSignedInSession = true}) {
    if (err is FirebaseException) {
      final code = err.code.toLowerCase();
      if (code == 'unauthenticated' ||
          code == 'user-token-expired' ||
          code == 'invalid-user-token' ||
          !hasSignedInSession) {
        return 'Your sign-in session has expired. Please sign in again and tap Retry.';
      }
      if (code == 'permission-denied') {
        return 'Unable to save itinerary because Firestore rejected the write. Your plan is still here — tap Retry.';
      }
      if (code == 'unavailable' ||
          code == 'deadline-exceeded' ||
          code == 'aborted') {
        return 'Connection interrupted while saving. Your plan is still here — tap Retry to resume safely without creating duplicates.';
      }
    }
    final raw = err.toString().toLowerCase();
    if (!hasSignedInSession ||
        raw.contains('sign in') ||
        raw.contains('unauthenticated')) {
      return 'Your sign-in session has expired. Please sign in again and tap Retry.';
    }
    if (raw.contains('permission-denied')) {
      return 'Unable to save itinerary because Firestore rejected the write. Your plan is still here — tap Retry.';
    }
    if (raw.contains('network') ||
        raw.contains('unavailable') ||
        raw.contains('timeout')) {
      return 'Connection interrupted while saving. Your plan is still here — tap Retry to resume safely without creating duplicates.';
    }
    return 'Unable to save this itinerary right now. Your plan is still here — tap Retry.';
  }

  Future<void> _buildItineraryFromCard(
    AiRouteCard card,
    TravelPlanningState state, {
    String applyMode = 'NEW_TRIP',
    String? cardKey,
    List<AiStopDraft>? selectedStops,
  }) async {
    final lockKey = cardKey ?? '${card.title}_${card.stops.length}';
    if (_isBuildingTrip || _inFlightSaveCardKeys.contains(lockKey)) return;

    // Prevent duplicate trips from double-tapping Save to Plans on an already-saved card
    if (cardKey != null &&
        (state.linkedTripId == null || state.linkedTripId!.isEmpty) &&
        _savedTripIdByCardKey.containsKey(cardKey)) {
      final existingSavedId = _savedTripIdByCardKey[cardKey]!;
      if (mounted) context.push('/plan/$existingSavedId');
      return;
    }

    _inFlightSaveCardKeys.add(lockKey);
    setState(() => _isBuildingTrip = true);
    bool hasSignedInSession = false;

    try {
      final authUser = ref.read(authStateProvider).value ??
          ref.read(authRepositoryProvider).currentUser;
      final uid = authUser?.uid.trim() ?? '';
      hasSignedInSession = uid.isNotEmpty;
      if (uid.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please sign in to save this itinerary to Plans.'),
            ),
          );
        }
        return;
      }

      UserProfile? profile = ref.read(userProfileProvider).value;
      if (profile == null || profile.uid != uid) {
        try {
          profile =
              await ref.read(profileRepositoryProvider).fetchLatestProfile(uid);
        } catch (_) {
          // Fall back to authUser displayName below.
        }
      }
      final repo = ref.read(tripRepositoryProvider);

      final ownerName = (profile?.displayName.trim().isNotEmpty == true)
          ? profile!.displayName.trim()
          : ((authUser?.displayName.trim().isNotEmpty == true)
              ? authUser!.displayName.trim()
              : 'Traveler');
      final ownerInitials = profile?.initials ??
          (ownerName.length >= 2
              ? ownerName.substring(0, 2).toUpperCase()
              : ownerName.toUpperCase());
      final ownerPhotoUrl = profile?.photoUrl;

      // ── Existing Linked Trip Plan: append ONLY selected stops to THIS trip ──
      if (state.linkedTripId != null && state.linkedTripId!.isNotEmpty) {
        final targetTripId = state.linkedTripId!;
        Trip? existingTrip = ref.read(tripDetailProvider(targetTripId)).value;
        if (existingTrip == null) {
          try {
            existingTrip = await repo.watchTrip(targetTripId).first;
          } catch (_) {
            // Checked below.
          }
        }
        if (existingTrip == null) {
          throw StateError(
            'Unable to locate the linked trip plan. Please reopen it from Plans and try again.',
          );
        }
        if (!existingTrip.canEdit(uid)) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'View-only access: You can ask travel questions, but only Owners and Editors can modify this trip plan.',
                ),
              ),
            );
          }
          return;
        }

        final candidateDrafts = selectedStops ?? card.stops;
        if (candidateDrafts.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Please select at least one activity to add.'),
              ),
            );
          }
          return;
        }

        List<TripStop> existingStops =
            ref.read(tripStopsProvider(targetTripId)).value ?? const <TripStop>[];
        if (existingStops.isEmpty && existingTrip.stopCount > 0) {
          try {
            existingStops = await repo.watchStops(targetTripId).first;
          } catch (_) {
            // Continue with available cached stops.
          }
        }
        final existingTitles = existingStops
            .map((s) => s.title.trim().toLowerCase())
            .toSet();
        final existingTimeSlots = <(int, String)>{
          for (final s in existingStops)
            if (s.dayIndex > 0 && s.startTime.trim().isNotEmpty)
              (s.dayIndex, s.startTime.trim()),
        };

        final maxRankByDay = <int, double>{};
        for (final s in existingStops) {
          final prev = maxRankByDay[s.dayIndex] ?? 0.0;
          if (s.orderRank > prev) maxRankByDay[s.dayIndex] = s.orderRank;
        }

        final maxDays = existingTrip.totalDays.clamp(1, 30);
        final stopsToAdd = <TripStop>[];
        int skippedDuplicates = 0;
        int timeConflictCount = 0;

        for (final draft in candidateDrafts) {
          final normalizedTitle = draft.title.trim().toLowerCase();
          if (normalizedTitle.isEmpty || existingTitles.contains(normalizedTitle)) {
            skippedDuplicates++;
            continue;
          }
          final targetDay = applyMode == 'CHECKLIST'
              ? 0
              : draft.dayIndex.clamp(1, maxDays);
          final slotKey = (targetDay, draft.startTime.trim());
          if (targetDay > 0 &&
              draft.startTime.trim().isNotEmpty &&
              existingTimeSlots.contains(slotKey)) {
            timeConflictCount++;
          } else if (targetDay > 0 && draft.startTime.trim().isNotEmpty) {
            existingTimeSlots.add(slotKey);
          }

          final nextRank = (maxRankByDay[targetDay] ?? 0.0) + 1000.0;
          maxRankByDay[targetDay] = nextRank;
          existingTitles.add(normalizedTitle);

          stopsToAdd.add(
            TripStop(
              id: '',
              dayIndex: targetDay,
              orderRank: nextRank,
              title: draft.title.trim(),
              category: draft.category.trim().isEmpty
                  ? 'Landmark'
                  : draft.category.trim(),
              startTime: draft.startTime.trim(),
              endTime: draft.endTime.trim(),
              statusBadge: draft.requiresAdvanceBooking ? 'BOOK AHEAD' : null,
              note: draft.note.trim(),
              address: draft.address.trim(),
              lat: draft.lat,
              lng: draft.lng,
              imageUrl: draft.imageUrl,
              pricing: draft.pricing,
              transitToNext: draft.transitToNext,
              updatedBy: uid,
            ),
          );
        }

        if (stopsToAdd.isEmpty) {
          if (mounted) {
            setState(() {
              final bucket = _locallyAddedStopKeysByTrip.putIfAbsent(
                targetTripId,
                () => <String>{},
              );
              for (final d in candidateDrafts) {
                bucket.add(d.title.trim().toLowerCase());
              }
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  skippedDuplicates > 0
                      ? 'All selected activities are already in "${existingTrip.title}".'
                      : 'No new activities to add.',
                ),
              ),
            );
          }
          return;
        }

        final addedStops = await repo.batchAddStops(targetTripId, stopsToAdd);
        final addedCount = addedStops.length;

        Trip afterTrip = existingTrip;
        if (!existingTrip.createdWithAI) {
          try {
            afterTrip = existingTrip.copyWith(createdWithAI: true);
            await repo.updateTrip(afterTrip);
          } catch (e) {
            debugPrint('[AskAI] Non-fatal createdWithAI flag update failed: $e');
          }
        }

        if (addedCount > 0) {
          try {
            final nextStops = [...existingStops, ...addedStops];
            final stopSummaries = addedStops.map((s) {
              final dayLabel = _formatTargetDayLabel(existingTrip!, s.dayIndex);
              return '${s.title.trim()} ($dayLabel)';
            }).toList();
            final detailList = stopSummaries.length <= 4
                ? stopSummaries.join(', ')
                : '${stopSummaries.take(3).join(', ')} and ${stopSummaries.length - 3} more';
            await repo.recordAutoVersion(
              trip: afterTrip.copyWith(stopCount: nextStops.length),
              stops: nextStops,
              beforeTrip: existingTrip,
              beforeStops: existingStops,
              summary:
                  'Updated itinerary through Ask AI: added $addedCount ${addedCount == 1 ? 'stop' : 'stops'} ($detailList).',
              savedByUid: uid,
              savedByName: ownerName,
              savedByInitials: ownerInitials,
              savedByPhotoUrl: ownerPhotoUrl,
              forceNew: true,
            );
          } catch (e) {
            debugPrint('[AskAI] Non-fatal version history save failed: $e');
          }
        }

        if (!mounted) return;
        setState(() {
          final bucket = _locallyAddedStopKeysByTrip.putIfAbsent(
            targetTripId,
            () => <String>{},
          );
          for (final s in addedStops) {
            bucket.add(s.title.trim().toLowerCase());
          }
        });

        final tripLabel = existingTrip.title;
        final notes = <String>[];
        if (skippedDuplicates > 0) {
          notes.add('$skippedDuplicates duplicate skipped');
        }
        if (timeConflictCount > 0) {
          notes.add(
            '$timeConflictCount time ${timeConflictCount == 1 ? 'overlap' : 'overlaps'} noted',
          );
        }
        final suffix = notes.isEmpty ? '' : ' (${notes.join(', ')})';
        final baseMsg = applyMode == 'CHECKLIST'
            ? 'Added $addedCount ${addedCount == 1 ? 'idea' : 'ideas'} to Unscheduled in "$tripLabel"$suffix'
            : 'Added $addedCount ${addedCount == 1 ? 'activity' : 'activities'} to "$tripLabel"$suffix';

        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(baseMsg),
            action: SnackBarAction(
              label: 'View Plan',
              onPressed: () {
                if (mounted) context.push('/plan/$targetTripId');
              },
            ),
          ),
        );
        return;
      }

      // ── Standalone Ask AI Flow: create a brand-new Trip Plan ──
      final chosenStandaloneStops =
          (selectedStops != null && selectedStops.isNotEmpty)
              ? selectedStops
              : card.stops;
      AiBudgetSummary? effectiveStandaloneSummary = card.budgetSummary;
      if (selectedStops != null &&
          selectedStops.isNotEmpty &&
          selectedStops.length != card.stops.length &&
          card.budgetSummary != null) {
        final subsetRecalc =
            await ref.read(askAiRepositoryProvider).recalculateBudget(
                  stops: chosenStandaloneStops,
                  currentSummary: card.budgetSummary!,
                  pricingStatus: card.pricingStatus,
                  budgetIncludesAccommodation:
                      state.budgetIncludesAccommodation,
                  budgetIncludesFlights: state.budgetIncludesFlights,
                );
        if (subsetRecalc != null) {
          effectiveStandaloneSummary = subsetRecalc;
        }
      }

      final firstWithCoords = chosenStandaloneStops.isNotEmpty
          ? chosenStandaloneStops.firstWhere(
              (s) => s.lat != 0 || s.lng != 0,
              orElse: () => chosenStandaloneStops.first,
            )
          : null;

      final isFlexible = card.isFlexible;
      final parsedStart = !isFlexible && card.startDate != null
          ? DateTime.tryParse(card.startDate!)
          : null;
      final parsedEnd = !isFlexible && card.endDate != null
          ? DateTime.tryParse(card.endDate!)
          : null;

      final summary = effectiveStandaloneSummary;
      final simpleTitle = card.city.trim().isNotEmpty
          ? card.city.trim()
          : (card.country.trim().isNotEmpty
              ? card.country.trim()
              : card.title.trim());
      final resolvedBudgetCurrency =
          (summary?.userBudgetCurrency ?? state.budgetCurrency)?.trim().toUpperCase();
      final resolvedUserBudgetMinor = summary != null
          ? (summary.userBudgetAmount * 100).round().clamp(0, 100000000)
          : (state.budgetAmount != null
              ? (state.budgetAmount! * 100).round().clamp(0, 100000000)
              : null);
      final resolvedBaseCurrency =
          card.currency.trim().isNotEmpty ? card.currency.trim().toUpperCase() : 'SGD';
      final effectiveEstimatedDestMinor =
          summary?.estimatedTotalDestinationMinor ??
              card.totalEstimatedBudgetMinor;
      final dayCounters = <int, int>{};
      final stopsToCreate = <TripStop>[];
      for (final draft in chosenStandaloneStops) {
        final safeDay = draft.dayIndex.clamp(0, 60);
        final idxInDay = (dayCounters[safeDay] ?? 0) + 1;
        dayCounters[safeDay] = idxInDay;
        stopsToCreate.add(
          TripStop(
            id: '',
            dayIndex: safeDay,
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
            imageUrl: draft.imageUrl,
            pricing: draft.pricing,
            transitToNext: draft.transitToNext,
            updatedBy: uid,
          ),
        );
      }

      // Reuse a stable saveOperationId per card so retries & network interruptions
      // safely resume the exact same save operation without creating duplicate trips.
      final saveOperationId = _saveOperationIdByCardKey.putIfAbsent(
        lockKey,
        () =>
            '${state.conversationId.isNotEmpty ? state.conversationId : 'conv'}_${lockKey}_${DateTime.now().millisecondsSinceEpoch}',
      );

      final tripPrefsMap = <String, List<String>>{
        if (card.travelInterests.isNotEmpty) 'interests': card.travelInterests,
        if (card.confirmedExperiences.isNotEmpty)
          'experiences': card.confirmedExperiences,
        if (card.confirmedAvoidances.isNotEmpty)
          'avoidances': card.confirmedAvoidances,
        if (card.confirmedSpecialNeeds.isNotEmpty)
          'specialNeeds': card.confirmedSpecialNeeds,
        if (card.confirmedSurprises.isNotEmpty)
          'surprises': card.confirmedSurprises,
      };

      final createdTrip = await repo.createTripWithStops(
        uid: uid,
        ownerName: ownerName,
        ownerInitials: ownerInitials,
        ownerPhotoUrl: ownerPhotoUrl,
        saveOperationId: saveOperationId,
        title: simpleTitle,
        destinationCity: card.city,
        destinationCountry: card.country,
        destinationLat: firstWithCoords?.lat ?? state.destinationLat ?? 0,
        destinationLng: firstWithCoords?.lng ?? state.destinationLng ?? 0,
        travelDateMode: (isFlexible || parsedStart == null || parsedEnd == null)
            ? TravelDateMode.flexibleDuration
            : TravelDateMode.specificDates,
        startDate: isFlexible ? null : parsedStart,
        endDate: isFlexible ? null : parsedEnd,
        tripDuration: card.tripDuration.clamp(1, 30),
        preferredTravelPeriod: card.preferredTravelPeriod,
        groupSize: summary?.groupSize ?? state.groupSize,
        budgetType: summary?.budgetType ?? state.budgetType,
        budgetCurrency: resolvedBudgetCurrency,
        userBudgetMinor: resolvedUserBudgetMinor,
        createdWithAI: true,
        baseCurrency: resolvedBaseCurrency,
        budgetMinor: (resolvedUserBudgetMinor != null &&
                resolvedUserBudgetMinor > 0 &&
                (resolvedBudgetCurrency == null ||
                    resolvedBudgetCurrency == resolvedBaseCurrency))
            ? resolvedUserBudgetMinor
            : (effectiveEstimatedDestMinor > 0
                ? effectiveEstimatedDestMinor
                : 0),
        stops: stopsToCreate,
        travelPreferences: tripPrefsMap.isNotEmpty ? tripPrefsMap : null,
        aiBudgetSummary: summary?.toMap(),
      );

      if (cardKey != null) {
        _savedTripIdByCardKey[cardKey] = createdTrip.id;
      }
      _saveOperationIdByCardKey.remove(lockKey);

      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Itinerary saved successfully (${stopsToCreate.length} ${stopsToCreate.length == 1 ? 'stop' : 'stops'}).',
          ),
          action: SnackBarAction(
            label: 'View Plan',
            onPressed: () {
              if (mounted) context.push('/plan/${createdTrip.id}');
            },
          ),
        ),
      );
      context.push('/plan/${createdTrip.id}');
    } catch (e, st) {
      if (e is FirebaseException) {
        debugPrint(
          '[AskAI] Failed to save itinerary (FirebaseException code=${e.code}, plugin=${e.plugin}, message=${e.message})\n$st',
        );
      } else {
        debugPrint('[AskAI] Failed to save itinerary: $e\n$st');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: PlanoraColors.danger,
            content: Text(
              _friendlySaveError(e, hasSignedInSession: hasSignedInSession),
            ),
            action: SnackBarAction(
              label: 'Retry',
              textColor: Colors.white,
              onPressed: () => _buildItineraryFromCard(
                card,
                state,
                applyMode: applyMode,
                cardKey: cardKey,
                selectedStops: selectedStops,
              ),
            ),
          ),
        );
      }
    } finally {
      _inFlightSaveCardKeys.remove(lockKey);
      if (mounted) setState(() => _isBuildingTrip = false);
    }
  }

  String _formatTargetDayLabel(Trip trip, int dayIndex) {
    if (dayIndex <= 0) return 'Unscheduled';
    if (!trip.isFlexible && trip.startDate != null) {
      final date = trip.startDate!.add(Duration(days: dayIndex - 1));
      return DateFormat('MMM d').format(date);
    }
    return 'Day $dayIndex';
  }

  void _scrollToBottom({bool force = false}) {
    if (!force && _userScrolledUp) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      if (!force && _userScrolledUp) return;
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.detached) {
        return;
      }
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

  void _openMobileConversationsSheet(List<AiConversation> initialConversations) {
    String? openSwipeId;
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
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return Consumer(
              builder: (context, sheetRef, _) {
                final liveConversations =
                    sheetRef.watch(aiConversationsStreamProvider).value ??
                        initialConversations;
                return SafeArea(
                  top: false,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () {
                      if (openSwipeId != null) {
                        setSheetState(() => openSwipeId = null);
                      }
                    },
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
                                    'CONVERSATIONS (${liveConversations.length})',
                                    key: const ValueKey(
                                      'mobile-conversations-count-label',
                                    ),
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
                            if (liveConversations.isEmpty)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 20),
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
                                  itemCount: liveConversations.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 8),
                                  itemBuilder: (context, index) {
                                    final conv = liveConversations[index];
                                    final selected =
                                        conv.id == _activeConversationId;
                                    return _SwipeableConversationCard(
                                      key: ValueKey('swipeable-conv-${conv.id}'),
                                      conversationId: conv.id,
                                      revealBackgroundColor:
                                          PlanoraColors.surface,
                                      isOpen: openSwipeId == conv.id,
                                      onOpenChanged: (isOpen) {
                                        setSheetState(() {
                                          openSwipeId = isOpen ? conv.id : null;
                                        });
                                      },
                                      onDeleteTap: () async {
                                        final deleted =
                                            await _confirmAndDeleteConversation(
                                          conv,
                                        );
                                        if (deleted && sheetCtx.mounted) {
                                          setSheetState(() {
                                            if (openSwipeId == conv.id) {
                                              openSwipeId = null;
                                            }
                                          });
                                        }
                                      },
                                      child: PlanoraCard(
                                        backgroundColor: selected
                                            ? PlanoraColors.accentSoft
                                            : PlanoraColors.surfaceSecondary,
                                        borderColor: selected
                                            ? PlanoraColors.accentBorder
                                            : PlanoraColors.border,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 14,
                                        ),
                                        onTap: () {
                                          if (openSwipeId != null) {
                                            setSheetState(
                                              () => openSwipeId = null,
                                            );
                                            return;
                                          }
                                          setState(() {
                                            _activeConversationId = conv.id;
                                            _errorMessage = null;
                                          });
                                          Navigator.of(ctx).pop();
                                        },
                                        child: Row(
                                          children: [
                                            Image.asset(
                                              PlanoraAssets.navAskAi,
                                              width: 24,
                                              height: 24,
                                              fit: BoxFit.contain,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                conv.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style:
                                                    PlanoraTypography.titleSmall,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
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
          if (!mounted) return;
          _consumePendingPrompt();
        });
      }
    });

    ref.listen<Trip?>(pendingAiTripContextProvider, (prev, next) {
      if (next != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _consumePendingTripContext();
        });
      }
    });

    // Keep the signed-in user's Profile Travel Preferences actively watched so
    // Ask AI always has the latest saved preferences ready for prefill & recs.
    final profile = ref.watch(userProfileProvider).value;
    final liveProfileTaste = profile?.travelTaste ?? _freshSavedTaste;
    if (_freshSavedTaste != null &&
        profile != null &&
        _tastesEqual(profile.travelTaste, _freshSavedTaste!)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _freshSavedTaste != null) {
          setState(() => _freshSavedTaste = null);
        }
      });
    }
    final resolvedProfileTaste = _freshSavedTaste ?? liveProfileTaste;
    final conversations =
        ref.watch(aiConversationsStreamProvider).value ?? const <AiConversation>[];
    final activeConv = _resolveActiveConversation(conversations);
    final pad = context.horizontalPadding;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final isKeyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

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
                            const PlanoraStatusTag(
                              label: 'GEMINI AI',
                              tone: PlanoraTagTone.sage,
                            ),
                          ],
                        ),
                        if (activeConv != null &&
                            activeConv.planningState.linkedTripId != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: NavigationArrowInteraction(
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
                                          activeConv.planningState
                                                  .linkedTripTitle ??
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
                                      const AnimatedNavigationArrow(
                                        icon: LucideIcons.chevronRight,
                                        size: 13,
                                        color: PlanoraColors.accentInk,
                                        slideDistance: 4.0,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: 'Parse Travel Link',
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
                  onRecommendDestinations: () => _sendPrompt(
                    promptText:
                        'Recommend destinations based on my travel preferences',
                    structuredSelection: const {
                      'destinationAction': 'RECOMMEND',
                    },
                  ),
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

                    final msg = _applyHydratedPricingToMessage(
                      activeConv.messages[index],
                    );
                    final checkingStopKeys =
                        _checkingPriceStopKeysByMessageId[msg.id] ??
                            const <String>{};
                    final isLatestAssistant = !msg.isUser &&
                        index == activeConv.messages.length - 1 &&
                        !_isSending;
                    final linkedTripId = activeConv.planningState.linkedTripId;
                    final linkedTrip = linkedTripId != null
                        ? ref.watch(tripDetailProvider(linkedTripId)).value
                        : null;
                    final linkedTripStops = linkedTripId != null
                        ? (ref.watch(tripStopsProvider(linkedTripId)).value ??
                            const <TripStop>[])
                        : const <TripStop>[];
                    final addedStopKeys = linkedTripId != null
                        ? <String>{
                            ...linkedTripStops
                                .map((s) => s.title.trim().toLowerCase()),
                            ...?_locallyAddedStopKeysByTrip[linkedTripId],
                          }
                        : const <String>{};
                    final currentUid = ref.watch(authStateProvider).value?.uid;
                    final isViewerOnLinkedTrip =
                        linkedTrip != null && linkedTrip.isViewer(currentUid);

                    final shouldStream = !msg.isUser &&
                        _pendingStreamMessageIds.contains(msg.id) &&
                        !_completedStreamMessageIds.contains(msg.id);
                    final fadeInStructuredCards = !msg.isUser &&
                        _justFinishedStreamIds.contains(msg.id);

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
                                ? _UserMessageBubble(
                                    message: msg,
                                    fallbackLocalBytes:
                                        _localImageBytesByMessageId[msg.id],
                                  )
                                : _AssistantMessageCard(
                                    message: msg,
                                    planningState: activeConv.planningState,
                                    profileTaste: resolvedProfileTaste,
                                    showInteractiveControls: isLatestAssistant,
                                    animateStream: shouldStream,
                                    fadeInCards: fadeInStructuredCards,
                                    onStreamProgress: () =>
                                        _scrollToBottom(force: false),
                                    onStreamCompleted: () =>
                                        _markMessageStreamCompleted(msg.id),
                                    isBuildingTrip: _isBuildingTrip,
                                    savedTripId: _savedTripIdByCardKey[msg.id],
                                    onViewSavedTrip: (tripId) =>
                                        context.push('/plan/$tripId'),
                                    isReadOnlyLinkedTrip: isViewerOnLinkedTrip,
                                    addedStopKeys: addedStopKeys,
                                    checkingStopKeys: checkingStopKeys,
                                    onSuggestionTap: (s) =>
                                        _sendPrompt(promptText: s),
                                    onStructuredReply: (text, selection) =>
                                        _sendPrompt(
                                      promptText: text,
                                      structuredSelection: selection,
                                    ),
                                    onRefinePreferences: () =>
                                        _handleRefinePreferences(),
                                    onSetTravelPreferences: (pendingPrompt) =>
                                        _handleRefinePreferences(
                                      resumePrompt: pendingPrompt,
                                    ),
                                    onContinueWithoutPreferences:
                                        (pendingPrompt) => _sendPrompt(
                                      promptText:
                                          'Continue without preferences',
                                      structuredSelection: {
                                        'destinationAction':
                                            'CONTINUE_WITHOUT_PREFERENCES',
                                        'ignorePreferences': true,
                                        if (pendingPrompt != null &&
                                            pendingPrompt.trim().isNotEmpty)
                                          'originalRequestPrompt':
                                              pendingPrompt.trim(),
                                      },
                                    ),
                                    onRecalculateSubsetBudget:
                                        (card, selectedStops) =>
                                            card.budgetSummary == null
                                                ? Future.value(null)
                                                : ref
                                                    .read(
                                                      askAiRepositoryProvider,
                                                    )
                                                    .recalculateBudget(
                                                      stops: selectedStops,
                                                      currentSummary:
                                                          card.budgetSummary!,
                                                      pricingStatus:
                                                          card.pricingStatus,
                                                      budgetIncludesAccommodation:
                                                          activeConv
                                                              .planningState
                                                              .budgetIncludesAccommodation,
                                                      budgetIncludesFlights:
                                                          activeConv
                                                              .planningState
                                                              .budgetIncludesFlights,
                                                    ),
                                    onBuildItinerary: (card, selectedStops) =>
                                        _buildItineraryFromCard(
                                      card,
                                      activeConv.planningState,
                                      applyMode: msg.applyMode,
                                      cardKey: msg.id,
                                      selectedStops: selectedStops,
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Icon(
                              LucideIcons.circleAlert,
                              size: 16,
                              color: PlanoraColors.danger,
                            ),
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
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (_lastFailedPrompt != null ||
                              _lastFailedImage != null)
                            PlanoraButton(
                              key: const ValueKey('ask-ai-retry-btn'),
                              label: 'Retry',
                              icon: LucideIcons.refreshCw,
                              variant: PlanoraButtonVariant.secondary,
                              compact: true,
                              onPressed: _isSending
                                  ? null
                                  : () => _sendPrompt(
                                        promptText: _lastFailedPrompt ?? '',
                                        imageOverride: _lastFailedImage,
                                        structuredSelection:
                                            _lastFailedStructuredSelection,
                                        isRetry: true,
                                      ),
                            ),
                          PlanoraButton(
                            label: 'Dismiss',
                            variant: PlanoraButtonVariant.ghost,
                            compact: true,
                            onPressed: () => setState(() {
                              _errorMessage = null;
                              _lastFailedPrompt = null;
                              _lastFailedImage = null;
                              _lastFailedStructuredSelection = null;
                            }),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

        // Bottom Message Input Composer (Multi-line card with internal bottom-right + and Send)
        Container(
          decoration: const BoxDecoration(
            color: PlanoraColors.canvas,
            border: Border(top: BorderSide(color: PlanoraColors.border)),
          ),
          padding: EdgeInsets.fromLTRB(pad, 8, pad, isKeyboardOpen ? 8 : 10),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: AnimatedBuilder(
                animation: _inputFocusNode,
                builder: (context, child) {
                  final isFocused = _inputFocusNode.hasFocus;
                  return AnimatedContainer(
                    key: const ValueKey('ask-ai-composer-card'),
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: PlanoraColors.surface,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: isFocused
                            ? PlanoraColors.accent
                            : PlanoraColors.borderStrong,
                        width: isFocused ? 1.5 : 1.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: isFocused
                              ? const Color(0x18286EA8)
                              : const Color(0x0D1B2B3A),
                          blurRadius: isFocused ? 14 : 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: child,
                  );
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_attachedImage != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 2),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ClipRRect(
                                borderRadius: PlanoraRadii.mdBorder,
                                child: Container(
                                  key: const ValueKey(
                                    'ask-ai-attachment-preview',
                                  ),
                                  width: 68,
                                  height: 68,
                                  decoration: BoxDecoration(
                                    color: PlanoraColors.surfaceSecondary,
                                    borderRadius: PlanoraRadii.mdBorder,
                                    border: Border.all(
                                      color: PlanoraColors.borderStrong,
                                    ),
                                  ),
                                  child: Image.memory(
                                    _attachedImage!.bytes,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => const Icon(
                                      LucideIcons.image,
                                      color: PlanoraColors.inkMuted,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: -6,
                                right: -6,
                                child: Material(
                                  color: PlanoraColors.ctaDark,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    key: const ValueKey(
                                      'ask-ai-remove-attachment-btn',
                                    ),
                                    customBorder: const CircleBorder(),
                                    onTap: _isSending
                                        ? null
                                        : () => setState(
                                            () => _attachedImage = null,
                                          ),
                                    child: const Padding(
                                      padding: EdgeInsets.all(4),
                                      child: Icon(
                                        LucideIcons.x,
                                        size: 13,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    TextField(
                      key: const ValueKey('ask-ai-message-input'),
                      controller: _inputCtrl,
                      focusNode: _inputFocusNode,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      minLines: 1,
                      maxLines: 5,
                      scrollPhysics: const ClampingScrollPhysics(),
                      style: PlanoraTypography.bodyMedium.copyWith(
                        color: PlanoraColors.inkPrimary,
                        height: 1.4,
                      ),
                      decoration: InputDecoration(
                        hintText: _attachedImage != null
                            ? 'Ask about this photo (optional)'
                            : 'Message',
                        hintStyle: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.inkMuted,
                          fontSize: 14.5,
                          height: 1.4,
                        ),
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.fromLTRB(
                          16,
                          12,
                          16,
                          6,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Tooltip(
                            message: 'Attach photo',
                            child: Material(
                              color: PlanoraColors.surfaceSecondary,
                              shape: const CircleBorder(
                                side: BorderSide(color: PlanoraColors.border),
                              ),
                              child: InkWell(
                                key: const ValueKey('ask-ai-attach-btn'),
                                customBorder: const CircleBorder(),
                                onTap: _isSending ? null : _openAttachmentMenu,
                                child: Opacity(
                                  opacity: _isSending ? 0.45 : 1.0,
                                  child: const SizedBox(
                                    width: 36,
                                    height: 36,
                                    child: Center(
                                      child: Icon(
                                        LucideIcons.plus,
                                        size: 18,
                                        color: PlanoraColors.inkPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (_isSending)
                            PlanoraButton(
                              label: 'Cancel',
                              icon: LucideIcons.x,
                              variant: PlanoraButtonVariant.secondary,
                              compact: true,
                              onPressed: _cancelGeneration,
                            )
                          else
                            Material(
                              color: PlanoraColors.accent,
                              borderRadius: PlanoraRadii.pillBorder,
                              child: InkWell(
                                key: const ValueKey('ask-ai-send-btn'),
                                borderRadius: PlanoraRadii.pillBorder,
                                onTap: () => _sendPrompt(),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        LucideIcons.send,
                                        size: 15,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Send',
                                        style: PlanoraTypography.labelLarge
                                            .copyWith(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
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
                                Image.asset(
                                  PlanoraAssets.emptyChat,
                                  width: 78,
                                  height: 78,
                                  fit: BoxFit.contain,
                                ),
                                const SizedBox(height: 10),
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
                            return _SwipeableConversationCard(
                              key: ValueKey('swipeable-sidebar-conv-${item.id}'),
                              conversationId: item.id,
                              revealBackgroundColor: PlanoraColors.surface,
                              isOpen: _openSwipeConversationId == item.id,
                              onOpenChanged: (isOpen) {
                                setState(() {
                                  _openSwipeConversationId =
                                      isOpen ? item.id : null;
                                });
                              },
                              onDeleteTap: () =>
                                  _confirmAndDeleteConversation(item),
                              child: PlanoraCard(
                                backgroundColor: selected
                                    ? PlanoraColors.accentSoft
                                    : PlanoraColors.surfaceSecondary,
                                borderColor: selected
                                    ? PlanoraColors.accentBorder
                                    : PlanoraColors.border,
                                padding: const EdgeInsets.all(12),
                                onTap: () {
                                  if (_openSwipeConversationId != null) {
                                    setState(
                                      () => _openSwipeConversationId = null,
                                    );
                                    return;
                                  }
                                  setState(() {
                                    _activeConversationId = item.id;
                                    _errorMessage = null;
                                  });
                                },
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
                                      style: PlanoraTypography.monoTag.copyWith(
                                        color: PlanoraColors.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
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
  const _AskAiEmptyState({
    required this.onPlanMyTrip,
    required this.onRecommendDestinations,
  });

  final VoidCallback onPlanMyTrip;
  final VoidCallback onRecommendDestinations;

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
                Image.asset(
                  PlanoraAssets.mascotAi,
                  width: 132,
                  height: 132,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: 16),
                Text(
                  'Where would you like to go?',
                  textAlign: TextAlign.center,
                  style: PlanoraTypography.headlineLarge,
                ),
                const SizedBox(height: 8),
                /** 
                Text(
                  'I can help you discover travel inspiration, nearby attractions, exciting activities, and personalized itineraries.',
                  textAlign: TextAlign.center,
                  style: PlanoraTypography.bodyMedium.copyWith(
                    color: PlanoraColors.inkSecondary,
                  ),
                ),
                */
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    PlanoraButton(
                      label: 'Plan My Trip',
                      icon: LucideIcons.sparkles,
                      variant: PlanoraButtonVariant.primary,
                      onPressed: onPlanMyTrip,
                    ),
                    PlanoraButton(
                      key: const ValueKey('empty-recommend-destinations-btn'),
                      label: 'Recommend Destinations',
                      icon: LucideIcons.compass,
                      variant: PlanoraButtonVariant.secondary,
                      onPressed: onRecommendDestinations,
                    ),
                  ],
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
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Image.asset(
              PlanoraAssets.mascotThinking,
              width: 82,
              height: 82,
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(height: 10),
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
  const _UserMessageBubble({
    required this.message,
    this.fallbackLocalBytes,
  });

  final AiChatMessage message;
  final Uint8List? fallbackLocalBytes;

  void _openFullImage(
    BuildContext context, {
    Uint8List? bytes,
    String? imageUrl,
  }) {
    if (bytes == null && (imageUrl == null || imageUrl.trim().isEmpty)) return;
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (dialogCtx) => Dialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540, maxHeight: 680),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Attached Photo',
                        style: PlanoraTypography.headlineMedium.copyWith(
                          fontSize: 17,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(LucideIcons.x, size: 18),
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: bytes != null
                        ? Image.memory(bytes, fit: BoxFit.contain)
                        : Image.network(
                            imageUrl!,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const Padding(
                              padding: EdgeInsets.all(32),
                              child: Icon(
                                LucideIcons.image,
                                size: 40,
                                color: PlanoraColors.inkMuted,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBytes =
        (message.localImageBytes != null && message.localImageBytes!.isNotEmpty)
            ? message.localImageBytes
            : (fallbackLocalBytes != null && fallbackLocalBytes!.isNotEmpty
                ? fallbackLocalBytes
                : null);
    final hasLocalBytes = effectiveBytes != null;
    final hasImageUrl =
        message.imageUrl != null && message.imageUrl!.trim().isNotEmpty;

    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: PlanoraColors.accentSoft,
            borderRadius: PlanoraRadii.cardBorder,
            border: Border.all(color: PlanoraColors.accentBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasLocalBytes || hasImageUrl) ...[
                GestureDetector(
                  key: ValueKey('user-msg-img-btn-${message.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openFullImage(
                    context,
                    bytes: effectiveBytes,
                    imageUrl: message.imageUrl,
                  ),
                  child: ClipRRect(
                    borderRadius: PlanoraRadii.mdBorder,
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 120,
                        minHeight: 96,
                        maxWidth: 220,
                        maxHeight: 190,
                      ),
                      color: PlanoraColors.surfaceSecondary,
                      child: hasLocalBytes
                          ? Image.memory(
                              effectiveBytes,
                              key: ValueKey('user-msg-img-${message.id}'),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            )
                          : Image.network(
                              message.imageUrl!,
                              key: ValueKey('user-msg-img-${message.id}'),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                    ),
                  ),
                ),
                if (message.text.trim().isNotEmpty) const SizedBox(height: 8),
              ],
              if (message.text.trim().isNotEmpty)
                Text(
                  message.text,
                  style: PlanoraTypography.bodyMedium.copyWith(
                    color: PlanoraColors.inkPrimary,
                  ),
                ),
            ],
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
    this.profileTaste,
    required this.showInteractiveControls,
    this.animateStream = false,
    this.fadeInCards = false,
    this.onStreamProgress,
    this.onStreamCompleted,
    required this.isBuildingTrip,
    this.savedTripId,
    this.onViewSavedTrip,
    this.isReadOnlyLinkedTrip = false,
    this.addedStopKeys = const <String>{},
    this.checkingStopKeys = const <String>{},
    required this.onSuggestionTap,
    required this.onStructuredReply,
    required this.onRefinePreferences,
    required this.onSetTravelPreferences,
    required this.onContinueWithoutPreferences,
    this.onRecalculateSubsetBudget,
    required this.onBuildItinerary,
  });

  final AiChatMessage message;
  final TravelPlanningState planningState;
  final TravelTaste? profileTaste;
  final bool showInteractiveControls;
  final bool animateStream;
  final bool fadeInCards;
  final VoidCallback? onStreamProgress;
  final VoidCallback? onStreamCompleted;
  final bool isBuildingTrip;
  final String? savedTripId;
  final ValueChanged<String>? onViewSavedTrip;
  final bool isReadOnlyLinkedTrip;
  final Set<String> addedStopKeys;
  final Set<String> checkingStopKeys;
  final ValueChanged<String> onSuggestionTap;
  final void Function(String promptText, Map<String, dynamic> selection)
      onStructuredReply;
  final VoidCallback onRefinePreferences;
  final ValueChanged<String?> onSetTravelPreferences;
  final ValueChanged<String?> onContinueWithoutPreferences;
  final Future<AiBudgetSummary?> Function(
    AiRouteCard card,
    List<AiStopDraft> selectedStops,
  )? onRecalculateSubsetBudget;
  final void Function(AiRouteCard card, List<AiStopDraft>? selectedStops)
      onBuildItinerary;

  @override
  Widget build(BuildContext context) {
    final provider = message.provider ?? '';
    final (String, PlanoraTagTone) providerBadge = provider.startsWith('groq')
        ? ('GROQ FALLBACK', PlanoraTagTone.ochre)
        : provider == 'planning-engine'
            ? ('PLANNING ASSISTANT', PlanoraTagTone.lavender)
            : provider == 'deepseek-pricing'
                ? ('LIVE PRICING', PlanoraTagTone.sage)
                : provider == 'preferences-validator' ||
                        provider == 'intent-router'
                    ? ('PLANORA AI', PlanoraTagTone.lavender)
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
                  Image.asset(
                    PlanoraAssets.mascotAi,
                    width: 22,
                    height: 22,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'PLANORA ASSISTANT',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PlanoraTypography.monoKicker,
                    ),
                  ),
                  if (message.provider != null) ...[
                    const SizedBox(width: 8),
                    PlanoraStatusTag(
                      label: providerBadge.$1,
                      tone: providerBadge.$2,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              StreamingText(
                key: ValueKey('assistant-stream-text-${message.id}'),
                text: message.text,
                style: PlanoraTypography.bodyMedium,
                animate: animateStream,
                onProgressTick: onStreamProgress,
                onCompleted: onStreamCompleted,
              ),
            ],
          ),
        ),

        // Wait until text finishes streaming before subtly fading in validated
        // cards and interactive controls (instant for Chat History / Reduce Motion / Skip).
        if (!animateStream) ...[

        // Interactive Inline Selectors (Never forced — user can also type naturally)
        if (showInteractiveControls &&
            (message.uiAction == 'DATE_MODE_SELECTOR' ||
                message.uiAction == 'SPECIFIC_DATE_RANGE_PICKER' ||
                message.uiAction == 'FLEXIBLE_DURATION_SELECTOR')) ...[
          const SizedBox(height: 10),
          PlanoraDurationPicker(
            key: ValueKey('ask-ai-duration-picker-${message.id}'),
            presentation: PlanoraDurationPickerPresentation.inlineCard,
            initialFlexible: message.uiAction == 'FLEXIBLE_DURATION_SELECTOR',
            initialSelection: _initialDurationSelectionFromState(
              planningState,
              preferFlexible: message.uiAction == 'FLEXIBLE_DURATION_SELECTOR',
            ),
            onConfirm: (selection) {
              final fmt = DateFormat('yyyy-MM-dd');
              if (selection.mode == TravelDateMode.specificDates &&
                  selection.startDate != null &&
                  selection.endDate != null) {
                final startYmd = fmt.format(selection.startDate!);
                final endYmd = fmt.format(selection.endDate!);
                final days = selection.totalDays;
                onStructuredReply(
                  'From $startYmd to $endYmd ($days ${days == 1 ? "day" : "days"})',
                  {
                    'travelDateMode': 'SPECIFIC_DATES',
                    'startDate': startYmd,
                    'endDate': endYmd,
                    'tripDuration': days,
                  },
                );
              } else {
                final days = selection.totalDays;
                onStructuredReply(
                  '$days ${days == 1 ? "day" : "days"}',
                  {
                    'travelDateMode': 'FLEXIBLE_DURATION',
                    'tripDuration': days,
                  },
                );
              }
            },
          ),
        ],

        if (showInteractiveControls &&
            message.uiAction == 'GROUP_SIZE_SELECTOR') ...[
          const SizedBox(height: 10),
          AskAiGroupSizeSelectorCard(
            key: ValueKey('group-size-card-${message.id}'),
            prefillHint: message.prefillHint,
            profileTaste: profileTaste,
            onConfirm: (groupSize, adults, children, companionLabel) {
              final breakdown = children > 0
                  ? '$adults ${adults == 1 ? 'adult' : 'adults'}, $children ${children == 1 ? 'child' : 'children'}'
                  : '$adults ${adults == 1 ? 'adult' : 'adults'}';
              final details = companionLabel != null
                  ? '$breakdown · $companionLabel'
                  : breakdown;
              onStructuredReply(
                '$groupSize ${groupSize == 1 ? 'traveller' : 'travellers'} ($details)',
                {
                  'groupSize': groupSize,
                  'adults': adults,
                  'children': children,
                  'companionLabel': ?companionLabel,
                },
              );
            },
          ),
        ],

        if (showInteractiveControls &&
            message.uiAction == 'TRAVEL_INTERESTS_SELECTOR') ...[
          const SizedBox(height: 10),
          AskAiTravelInterestsCard(
            key: ValueKey('travel-interests-card-${message.id}'),
            initialSelected: planningState.travelInterests,
            prefillHint: message.prefillHint,
            profileTaste: profileTaste,
            onConfirm: (selected, tripOverrides) => onStructuredReply(
              formatConfirmedPreferencesReply(
                interests: selected,
                tripOverrides: tripOverrides,
              ),
              {
                'travelInterests': selected,
                if (tripOverrides != null)
                  'tripPreferences': tripOverrides.toMap(),
                'tripPreferencesConfirmed': true,
              },
            ),
          ),
        ],

        if (message.uiAction == 'TRAVEL_PREFERENCES_SETUP') ...[
          const SizedBox(height: 10),
          PlanoraFadeInCard(
            animate: fadeInCards,
            child: AskAiTravelPreferencesSetupCard(
              isUnavailable: message.preferencesStatus == 'UNAVAILABLE',
              isInteractive: showInteractiveControls,
              onSetTravelPreferences: () =>
                  onSetTravelPreferences(message.pendingRequestPrompt),
              onContinueWithoutPreferences: () =>
                  onContinueWithoutPreferences(message.pendingRequestPrompt),
            ),
          ),
        ],

        if (message.attractions.isNotEmpty) ...[
          const SizedBox(height: 10),
          PlanoraFadeInCard(
            animate: fadeInCards,
            child: AskAiAttractionListCard(
              attractions: message.attractions,
            ),
          ),
        ],

        if (message.pricingCards.isNotEmpty) ...[
          const SizedBox(height: 10),
          PlanoraFadeInCard(
            animate: fadeInCards,
            child: AskAiPricingInquirySection(
              cards: message.pricingCards,
            ),
          ),
        ],

        if (message.attractions.isEmpty &&
            message.pricingCards.isEmpty &&
            message.sources.isNotEmpty) ...[
          const SizedBox(height: 8),
          AskAiSourceLinksRow(sources: message.sources),
        ],

        if (message.destinationRecommendations.isNotEmpty) ...[
          const SizedBox(height: 10),
          PlanoraFadeInCard(
            animate: fadeInCards,
            child: AskAiDestinationRecommendationsSection(
              key: ValueKey('dest-recs-${message.id}'),
              recommendations: message.destinationRecommendations,
              isInteractive: showInteractiveControls &&
                  message.uiAction == 'DESTINATION_RECOMMENDATIONS',
              onSelectDestination: (rec) => onStructuredReply(
                'I choose ${rec.fullLabel}',
                {
                  'selectedDestination': {
                    'city': rec.city,
                    'country': rec.country,
                    if (rec.countryCode.isNotEmpty)
                      'countryCode': rec.countryCode,
                    'lat': rec.lat,
                    'lng': rec.lng,
                    'destinationCurrency': rec.destinationCurrency,
                  },
                },
              ),
              onShowMore: () => onStructuredReply(
                'Show more destination recommendations',
                const {'destinationAction': 'SHOW_MORE'},
              ),
              onRefinePreferences: onRefinePreferences,
            ),
          ),
        ],

        if (showInteractiveControls &&
            message.uiAction == 'REFINE_PREFERENCES_SELECTOR') ...[
          const SizedBox(height: 10),
          AskAiRefinePreferencesCard(
            key: ValueKey('refine-prefs-card-${message.id}'),
            prefillHint: message.prefillHint,
            onConfirm: ({
              required interests,
              required tripPreferences,
              regionPreference,
            }) {
              final parts = <String>[
                if (regionPreference != null) 'Region: $regionPreference',
                if (interests.isNotEmpty) 'Interests: ${interests.join(', ')}',
              ];
              final summary = parts.isNotEmpty
                  ? 'Updated trip preferences (${parts.join(' · ')})'
                  : 'Updated trip preferences for recommendations';
              onStructuredReply(
                summary,
                {
                  'destinationAction': 'REFINE_PREFERENCES',
                  if (interests.isNotEmpty) 'travelInterests': interests,
                  'tripPreferences': tripPreferences.toMap(),
                  'regionPreference': ?regionPreference,
                },
              );
            },
          ),
        ],

        if (showInteractiveControls &&
            message.uiAction == 'BUDGET_TYPE_SELECTOR') ...[
          const SizedBox(height: 10),
          Wrap(
            key: const ValueKey('ask-ai-budget-type-selector'),
            spacing: 8,
            runSpacing: 8,
            children: [
              PlanoraButton(
                key: const ValueKey('ask-ai-budget-per-person-btn'),
                label: 'Per Person',
                variant: PlanoraButtonVariant.softAccent,
                compact: true,
                onPressed: () => onStructuredReply(
                  'Per Person',
                  {'budgetType': 'PER_PERSON'},
                ),
              ),
              PlanoraButton(
                key: const ValueKey('ask-ai-budget-whole-group-btn'),
                label: 'Whole Group',
                variant: PlanoraButtonVariant.secondary,
                compact: true,
                onPressed: () => onStructuredReply(
                  'Whole Group',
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

        // Grounded Structured Route Card (verified itinerary + Place-Based Pricing)
        if (message.routeCard != null) ...[
          const SizedBox(height: 10),
          PlanoraFadeInCard(
            animate: fadeInCards,
            child: _StructuredRouteCard(
              key: ValueKey('structured-route-card-${message.id}'),
              card: message.routeCard!,
              linkedTripTitle: planningState.linkedTripTitle,
              applyMode: message.applyMode,
              isBuilding: isBuildingTrip,
              savedTripId: savedTripId,
              onViewSavedTrip: onViewSavedTrip,
              isReadOnlyLinkedTrip: isReadOnlyLinkedTrip,
              addedStopKeys: addedStopKeys,
              checkingStopKeys: checkingStopKeys,
              onRecalculateSubsetBudget: onRecalculateSubsetBudget == null
                  ? null
                  : (selectedStops) => onRecalculateSubsetBudget!(
                        message.routeCard!,
                        selectedStops,
                      ),
              onBuild: (selectedStops) =>
                  onBuildItinerary(message.routeCard!, selectedStops),
            ),
          ),
        ],

        // Contextual Suggestions (semantically deduplicated against uiAction & duplicates)
        if (showInteractiveControls) ...[
          Builder(
            builder: (context) {
              final visibleSuggestions = _deduplicateAiSuggestions(message);
              if (visibleSuggestions.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: visibleSuggestions.map((suggestion) {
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
              );
            },
          ),
        ],
        ],
      ],
    );
  }
}

/// Maps any quick-reply / suggestion text to a canonical semantic action key so
/// functionally equivalent labels ("Total Group", "Total Group Budget", "Whole Group")
/// never render twice alongside structured interactive controls or duplicate chips.
String _semanticActionKey(String raw) {
  final norm = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (norm == 'per person' || norm == 'per pax' || norm == 'each') {
    return 'BUDGET_TYPE:PER_PERSON';
  }
  if (norm == 'whole group' ||
      norm == 'total group' ||
      norm == 'total group budget' ||
      norm == 'for group' ||
      norm == 'group budget') {
    return 'BUDGET_TYPE:TOTAL_GROUP';
  }
  if (norm == 'specific dates' || norm == 'exact dates') {
    return 'DATE_MODE:SPECIFIC';
  }
  if (norm == 'flexible dates' || norm == 'flexible duration') {
    return 'DATE_MODE:FLEXIBLE';
  }
  if (RegExp(r'^[a-z]{3}$').hasMatch(norm)) {
    return 'CURRENCY:${norm.toUpperCase()}';
  }
  return 'LABEL:$norm';
}

/// Filters `message.suggestions` to remove any action already provided by
/// `message.uiAction` as well as any duplicate semantic actions within the list.
List<String> _deduplicateAiSuggestions(AiChatMessage message) {
  if (message.suggestions.isEmpty) return const [];
  final coveredKeys = <String>{};
  switch (message.uiAction) {
    case 'BUDGET_TYPE_SELECTOR':
      coveredKeys.addAll(const [
        'BUDGET_TYPE:PER_PERSON',
        'BUDGET_TYPE:TOTAL_GROUP',
      ]);
      break;
    case 'DATE_MODE_SELECTOR':
    case 'SPECIFIC_DATE_RANGE_PICKER':
    case 'FLEXIBLE_DURATION_SELECTOR':
      coveredKeys.addAll(const [
        'DATE_MODE:SPECIFIC',
        'DATE_MODE:FLEXIBLE',
      ]);
      break;
    case 'CURRENCY_CONFIRM_SELECTOR':
      final opts = message.currencyOptions.isNotEmpty
          ? message.currencyOptions
          : const ['USD', 'MYR', 'SGD', 'JPY', 'EUR', 'GBP'];
      for (final code in opts) {
        coveredKeys.add('CURRENCY:${code.trim().toUpperCase()}');
      }
      break;
    case 'GROUP_SIZE_SELECTOR':
      coveredKeys.addAll(const [
        'LABEL:solo',
        'LABEL:partner / couple',
        'LABEL:couple',
        'LABEL:friends',
        'LABEL:family with kids',
      ]);
      break;
    case 'TRAVEL_INTERESTS_SELECTOR':
      coveredKeys.addAll(const [
        'LABEL:culture',
        'LABEL:food',
        'LABEL:adventure',
        'LABEL:nightlife',
        'LABEL:relaxation',
      ]);
      break;
  }

  final seen = <String>{...coveredKeys};
  final result = <String>[];
  for (final raw in message.suggestions) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final key = _semanticActionKey(trimmed);
    if (seen.add(key)) {
      result.add(trimmed);
    }
  }
  return result;
}

/// Builds an optional initial [PlanoraDurationSelection] from [TravelPlanningState]
/// so the shared inline duration picker reflects any previously collected values.
PlanoraDurationSelection? _initialDurationSelectionFromState(
  TravelPlanningState state, {
  required bool preferFlexible,
}) {
  if (preferFlexible) {
    return PlanoraDurationSelection.flexible(
      days: (state.tripDuration ?? 5).clamp(1, 30),
    );
  }
  final parsedStart =
      state.startDate != null ? DateTime.tryParse(state.startDate!) : null;
  final parsedEnd =
      state.endDate != null ? DateTime.tryParse(state.endDate!) : null;
  if (parsedStart != null && parsedEnd != null) {
    return PlanoraDurationSelection.specific(
      startDate: parsedStart,
      endDate: parsedEnd,
    );
  }
  return null;
}

class _StructuredRouteCard extends StatefulWidget {
  const _StructuredRouteCard({
    super.key,
    required this.card,
    this.linkedTripTitle,
    this.applyMode = 'NEW_TRIP',
    required this.isBuilding,
    this.savedTripId,
    this.onViewSavedTrip,
    this.isReadOnlyLinkedTrip = false,
    this.addedStopKeys = const <String>{},
    this.checkingStopKeys = const <String>{},
    this.onRecalculateSubsetBudget,
    required this.onBuild,
  });

  final AiRouteCard card;
  final String? linkedTripTitle;
  final String applyMode;
  final bool isBuilding;
  final String? savedTripId;
  final ValueChanged<String>? onViewSavedTrip;
  final bool isReadOnlyLinkedTrip;
  final Set<String> addedStopKeys;
  final Set<String> checkingStopKeys;
  final Future<AiBudgetSummary?> Function(List<AiStopDraft> selectedStops)?
      onRecalculateSubsetBudget;
  final ValueChanged<List<AiStopDraft>?> onBuild;

  @override
  State<_StructuredRouteCard> createState() => _StructuredRouteCardState();
}

class _StructuredRouteCardState extends State<_StructuredRouteCard> {
  static const int _initialStopPreviewCount = 10;
  bool _showAllStops = false;
  final Set<int> _selectedIndices = <int>{};
  AiBudgetSummary? _subsetBudgetSummary;
  int _subsetRecalcSeq = 0;

  bool get _isLinkedSelectionMode =>
      widget.linkedTripTitle != null && !widget.isReadOnlyLinkedTrip;

  bool _isStopAdded(AiStopDraft stop) =>
      widget.addedStopKeys.contains(stop.title.trim().toLowerCase());

  void _triggerSubsetBudgetRecalc() {
    if (!_isLinkedSelectionMode ||
        widget.card.budgetSummary == null ||
        widget.onRecalculateSubsetBudget == null) {
      return;
    }
    final active = <int>[
      for (final i in _selectedIndices)
        if (i >= 0 &&
            i < widget.card.stops.length &&
            !_isStopAdded(widget.card.stops[i]))
          i,
    ]..sort();
    if (active.isEmpty) {
      if (_subsetBudgetSummary != null) {
        setState(() => _subsetBudgetSummary = null);
      }
      return;
    }
    final chosen = [for (final i in active) widget.card.stops[i]];
    final seq = ++_subsetRecalcSeq;
    unawaited(
      widget.onRecalculateSubsetBudget!(chosen).then((recalc) {
        if (!mounted || seq != _subsetRecalcSeq || recalc == null) return;
        setState(() => _subsetBudgetSummary = recalc);
      }),
    );
  }

  void _toggleIndex(int index) {
    setState(() {
      if (_selectedIndices.contains(index)) {
        _selectedIndices.remove(index);
      } else {
        _selectedIndices.add(index);
      }
    });
    _triggerSubsetBudgetRecalc();
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final visibleCount = _showAllStops
        ? card.stops.length
        : (card.stops.length < _initialStopPreviewCount
            ? card.stops.length
            : _initialStopPreviewCount);

    final selectableIndices = <int>[
      for (int i = 0; i < card.stops.length; i++)
        if (!_isStopAdded(card.stops[i])) i,
    ];
    final activeSelectedIndices = <int>{
      for (final i in _selectedIndices)
        if (i >= 0 && i < card.stops.length && !_isStopAdded(card.stops[i])) i,
    };
    final selectedCount = activeSelectedIndices.length;
    final allSelectableSelected = selectableIndices.isNotEmpty &&
        selectedCount == selectableIndices.length;

    return PlanoraCard(
      borderColor: PlanoraColors.accentBorder,
      padding: const EdgeInsets.all(PlanoraSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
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

          const SizedBox(height: 10),
          TripOverviewBudgetCard(
            card: (_isLinkedSelectionMode &&
                    selectedCount > 0 &&
                    _subsetBudgetSummary != null)
                ? card.copyWith(budgetSummary: _subsetBudgetSummary)
                : card,
            isCheckingPrices: widget.checkingStopKeys.isNotEmpty,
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

          if (card.pacingNote != null && card.pacingNote!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: PlanoraColors.ochreSoft,
                borderRadius: PlanoraRadii.smBorder,
                border: Border.all(
                  color: PlanoraColors.ochre.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      LucideIcons.info,
                      size: 14,
                      color: PlanoraColors.ochreInk,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      card.pacingNote!,
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.ochreInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),

          // Selection toolbar for linked trips (Owner & Editor only)
          if (_isLinkedSelectionMode && card.stops.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: PlanoraColors.surfaceSecondary,
                borderRadius: PlanoraRadii.smBorder,
                border: Border.all(color: PlanoraColors.border),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    selectableIndices.isEmpty
                        ? 'All ${card.stops.length} activities added'
                        : '$selectedCount of ${selectableIndices.length} selected',
                    key: const ValueKey('ai-route-selected-count'),
                    style: PlanoraTypography.labelLarge.copyWith(
                      fontSize: 12.5,
                      color: PlanoraColors.inkPrimary,
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      TextButton(
                        key: const ValueKey('ai-route-select-all-btn'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: PlanoraColors.accentInk,
                        ),
                        onPressed: (widget.isBuilding ||
                                selectableIndices.isEmpty ||
                                allSelectableSelected)
                            ? null
                            : () {
                                setState(
                                  () => _selectedIndices
                                      .addAll(selectableIndices),
                                );
                                _triggerSubsetBudgetRecalc();
                              },
                        child: const Text('Select All'),
                      ),
                      TextButton(
                        key: const ValueKey('ai-route-deselect-all-btn'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: PlanoraColors.inkSecondary,
                        ),
                        onPressed:
                            (widget.isBuilding || selectedCount == 0)
                                ? null
                                : () {
                                    setState(() {
                                      _selectedIndices.clear();
                                      _subsetBudgetSummary = null;
                                    });
                                  },
                        child: const Text('Deselect All'),
                      ),
                    ],
                  ),
                  if (selectedCount > 0 && _subsetBudgetSummary != null)
                    Container(
                      key: const ValueKey('ai-route-selected-estimate'),
                      width: double.infinity,
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Selected $selectedCount ${selectedCount == 1 ? 'activity' : 'activities'} est.: ${_subsetBudgetSummary!.formattedEstimatedExpenditure}',
                        style: PlanoraTypography.monoTag.copyWith(
                          fontSize: 11,
                          color: PlanoraColors.accentInk,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],

          for (int i = 0; i < visibleCount; i++)
            Builder(
              builder: (context) {
                final stop = card.stops[i];
                final alreadyAdded =
                    _isLinkedSelectionMode && _isStopAdded(stop);
                final isSelected = activeSelectedIndices.contains(i);

                final rowContent = Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_isLinkedSelectionMode) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 10, right: 4),
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: Checkbox(
                              key: ValueKey('ai-route-stop-checkbox-$i'),
                              value: alreadyAdded ? true : isSelected,
                              activeColor: alreadyAdded
                                  ? PlanoraColors.sageInk
                                  : PlanoraColors.accent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(5),
                              ),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                              onChanged: (alreadyAdded || widget.isBuilding)
                                  ? null
                                  : (_) => _toggleIndex(i),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      PlanoraStopThumbnail(
                        key: ValueKey(
                          'route-stop-thumb-${stop.dayIndex}-${stop.title}',
                        ),
                        imageUrl: stop.imageUrl,
                        category: stop.category,
                        size: 54,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        () {
                                          final dur = stop.effectiveDurationMin;
                                          final durTag =
                                              dur != null ? ' · $dur min' : '';
                                          return stop.dayIndex == 0
                                              ? 'UNSCHEDULED · ${stop.category.toUpperCase()}'
                                              : 'DAY ${stop.dayIndex} · ${stop.startTime}$durTag · ${stop.category.toUpperCase()}';
                                        }(),
                                        style: PlanoraTypography.monoTag
                                            .copyWith(
                                          color: PlanoraColors.inkSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        stop.title,
                                        style: PlanoraTypography.titleSmall,
                                      ),
                                      if (stop.address.trim().isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Padding(
                                              padding: EdgeInsets.only(top: 2),
                                              child: Icon(
                                                LucideIcons.mapPin,
                                                size: 11,
                                                color: PlanoraColors.inkMuted,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                stop.address.trim(),
                                                softWrap: true,
                                                style: PlanoraTypography
                                                    .bodySmall
                                                    .copyWith(
                                                  fontSize: 11,
                                                  color: PlanoraColors.inkMuted,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                if (alreadyAdded) ...[
                                  const SizedBox(width: 6),
                                  PlanoraStatusTag(
                                    key: ValueKey('ai-route-stop-added-$i'),
                                    label: 'Added',
                                    tone: PlanoraTagTone.sage,
                                  ),
                                ] else if (stop.requiresAdvanceBooking) ...[
                                  const SizedBox(width: 6),
                                  const PlanoraStatusTag(
                                    label: 'BOOK AHEAD',
                                    tone: PlanoraTagTone.ochre,
                                  ),
                                ],
                              ],
                            ),
                            if (stop.note.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              _ExpandableStopNote(
                                key: ValueKey('ai-stop-note-$i'),
                                text: stop.note,
                              ),
                            ],
                            if (stop.openingHoursNote != null &&
                                stop.openingHoursNote!.trim().isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                stop.openingHoursNote!.trim(),
                                softWrap: true,
                                style: PlanoraTypography.bodySmall.copyWith(
                                  fontSize: 10.5,
                                  color: PlanoraColors.inkMuted,
                                ),
                              ),
                            ],
                            if (stop.pricing != null ||
                                widget.checkingStopKeys
                                    .contains('stop-$i')) ...[
                              const SizedBox(height: 6),
                              PlanoraPricingRow(
                                key: ValueKey('ai-stop-pricing-$i'),
                                pricing: stop.pricing,
                                category: stop.category,
                                isLoading: stop.pricing == null &&
                                    widget.checkingStopKeys
                                        .contains('stop-$i'),
                                showStatusTag: true,
                                compact: true,
                              ),
                            ],
                            if (stop.transitToNext != null) ...[
                              const SizedBox(height: 5),
                              _StopTransitLegRow(
                                transit: stop.transitToNext!,
                                budgetSummary: card.budgetSummary,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                );

                if (_isLinkedSelectionMode && !alreadyAdded) {
                  return InkWell(
                    borderRadius: PlanoraRadii.smBorder,
                    onTap: widget.isBuilding ? null : () => _toggleIndex(i),
                    child: rowContent,
                  );
                }
                return rowContent;
              },
            ),
          if (card.stops.length > _initialStopPreviewCount)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextButton.icon(
                key: const ValueKey('route-card-toggle-stops-btn'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  foregroundColor: PlanoraColors.accentInk,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(
                  _showAllStops
                      ? LucideIcons.chevronUp
                      : LucideIcons.chevronDown,
                  size: 15,
                ),
                label: Text(
                  _showAllStops
                      ? 'Show fewer stops'
                      : 'Show all ${card.stops.length} stops (+${card.stops.length - _initialStopPreviewCount} more)',
                  style: PlanoraTypography.labelLarge.copyWith(
                    fontSize: 12.5,
                    color: PlanoraColors.accentInk,
                  ),
                ),
                onPressed: () =>
                    setState(() => _showAllStops = !_showAllStops),
              ),
            ),
          const SizedBox(height: 6),
          if (widget.isReadOnlyLinkedTrip && widget.linkedTripTitle != null)
            Container(
              key: const ValueKey('ai-route-viewer-readonly-banner'),
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: PlanoraColors.lavenderSoft,
                borderRadius: PlanoraRadii.mdBorder,
                border: Border.all(color: PlanoraColors.border),
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.eye,
                    size: 15,
                    color: PlanoraColors.lavender,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'View-only access: Only Owners and Editors can apply AI changes to "${widget.linkedTripTitle}".',
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (_isLinkedSelectionMode)
            PlanoraButton(
              key: const ValueKey('ai-route-apply-btn'),
              label: selectableIndices.isEmpty
                  ? 'All Activities Added'
                  : (widget.applyMode == 'CHECKLIST'
                      ? 'Add $selectedCount Selected ${selectedCount == 1 ? 'Idea' : 'Ideas'}'
                      : 'Add $selectedCount Selected ${selectedCount == 1 ? 'Activity' : 'Activities'}'),
              loadingLabel: 'Saving...',
              successLabel: 'Saved!',
              icon: LucideIcons.route,
              variant: PlanoraButtonVariant.accent,
              fullWidth: true,
              isLoading: widget.isBuilding,
              onPressed: (widget.isBuilding || selectedCount == 0)
                  ? null
                  : () {
                      final ordered = activeSelectedIndices.toList()..sort();
                      final chosen = [
                        for (final idx in ordered) card.stops[idx],
                      ];
                      widget.onBuild(chosen);
                    },
            )
          else if (widget.savedTripId != null &&
              widget.savedTripId!.isNotEmpty)
            Row(
              key: const ValueKey('ai-route-saved-row'),
              children: [
                const Expanded(
                  child: PlanoraStatusTag(
                    label: 'Saved to Plans',
                    tone: PlanoraTagTone.sage,
                  ),
                ),
                const SizedBox(width: 8),
                PlanoraButton(
                  key: const ValueKey('ai-route-view-plan-btn'),
                  label: 'View Plan',
                  icon: LucideIcons.arrowRight,
                  variant: PlanoraButtonVariant.accent,
                  compact: true,
                  onPressed: widget.onViewSavedTrip == null
                      ? null
                      : () => widget.onViewSavedTrip!(widget.savedTripId!),
                ),
              ],
            )
          else
            PlanoraButton(
              key: const ValueKey('ai-route-apply-btn'),
              label: 'Save to Plans (${card.stops.length} Stops)',
              loadingLabel: 'Saving itinerary...',
              successLabel: 'Saved to Plans',
              icon: LucideIcons.route,
              variant: PlanoraButtonVariant.accent,
              fullWidth: true,
              isLoading: widget.isBuilding,
              onPressed: widget.isBuilding ? null : () => widget.onBuild(null),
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

/// Swipe-left wrapper for Ask AI Conversation History cards, matching My Trips
/// Swipe-to-Delete UI: hides Delete in normal state, reveals a red circular trash
/// icon + "Delete" label on swipe left, and never deletes directly on swipe.
class _SwipeableConversationCard extends StatefulWidget {
  const _SwipeableConversationCard({
    super.key,
    required this.conversationId,
    required this.isOpen,
    required this.onOpenChanged,
    required this.onDeleteTap,
    required this.child,
    this.revealBackgroundColor = PlanoraColors.surface,
  });

  final String conversationId;
  final bool isOpen;
  final ValueChanged<bool> onOpenChanged;
  final VoidCallback onDeleteTap;
  final Widget child;
  final Color revealBackgroundColor;

  @override
  State<_SwipeableConversationCard> createState() =>
      _SwipeableConversationCardState();
}

class _SwipeableConversationCardState
    extends State<_SwipeableConversationCard> {
  static const double _actionWidth = 88.0;
  double _dragOffset = 0.0;
  bool _dragging = false;

  double get _effectiveOffset {
    if (_dragging) return _dragOffset;
    return widget.isOpen ? -_actionWidth : 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final offset = _effectiveOffset;
    final revealOpacity = (-offset / _actionWidth).clamp(0.0, 1.0);

    return ClipRRect(
      borderRadius: PlanoraRadii.cardBorder,
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Positioned.fill(
            child: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 10),
              color: widget.revealBackgroundColor,
              child: IgnorePointer(
                ignoring: !widget.isOpen && revealOpacity < 0.4,
                child: Opacity(
                  opacity: revealOpacity,
                  child: InkWell(
                    key: ValueKey('conv-swipe-delete-${widget.conversationId}'),
                    borderRadius: PlanoraRadii.mdBorder,
                    onTap: widget.onDeleteTap,
                    child: SizedBox(
                      width: 68,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: const BoxDecoration(
                              color: PlanoraColors.dangerSoft,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              LucideIcons.trash2,
                              size: 16,
                              color: PlanoraColors.danger,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Delete',
                            style: PlanoraTypography.labelLarge.copyWith(
                              fontSize: 11,
                              color: PlanoraColors.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          GestureDetector(
            onHorizontalDragStart: (_) {
              setState(() {
                _dragging = true;
                _dragOffset = widget.isOpen ? -_actionWidth : 0.0;
              });
            },
            onHorizontalDragUpdate: (details) {
              setState(() {
                _dragOffset =
                    (_dragOffset + details.delta.dx).clamp(-_actionWidth, 0.0);
              });
            },
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              final shouldOpen =
                  velocity < -250 || _dragOffset < -(_actionWidth * 0.42);
              setState(() {
                _dragging = false;
                _dragOffset = shouldOpen ? -_actionWidth : 0.0;
              });
              widget.onOpenChanged(shouldOpen);
            },
            onHorizontalDragCancel: () {
              setState(() {
                _dragging = false;
                _dragOffset = widget.isOpen ? -_actionWidth : 0.0;
              });
            },
            child: AnimatedContainer(
              duration: _dragging
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(offset, 0, 0),
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}

/// Non-truncating description block for Ask AI stop cards with clean
/// Read more / Show less toggling for very long descriptions so important
/// reservation, allergy, or location details are never hidden behind ellipses.
class _ExpandableStopNote extends StatefulWidget {
  const _ExpandableStopNote({super.key, required this.text});

  final String text;

  @override
  State<_ExpandableStopNote> createState() => _ExpandableStopNoteState();
}

class _ExpandableStopNoteState extends State<_ExpandableStopNote> {
  static const int _collapseThresholdChars = 180;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final trimmed = widget.text.trim();
    final needsToggle = trimmed.length > _collapseThresholdChars;

    if (!needsToggle || _expanded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            trimmed,
            softWrap: true,
            style: PlanoraTypography.bodySmall,
          ),
          if (needsToggle)
            InkWell(
              onTap: () => setState(() => _expanded = false),
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Show less',
                  style: PlanoraTypography.labelLarge.copyWith(
                    fontSize: 11,
                    color: PlanoraColors.accentInk,
                  ),
                ),
              ),
            ),
        ],
      );
    }

    final preview = '${trimmed.substring(0, _collapseThresholdChars).trimRight()}...';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          preview,
          softWrap: true,
          style: PlanoraTypography.bodySmall,
        ),
        InkWell(
          onTap: () => setState(() => _expanded = true),
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'Read more',
              style: PlanoraTypography.labelLarge.copyWith(
                fontSize: 11,
                color: PlanoraColors.accentInk,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Route-based transit indicator between consecutive itinerary stops showing
/// mode, distance, travel time, transparent cost status, and selection reason.
class _StopTransitLegRow extends StatelessWidget {
  const _StopTransitLegRow({
    required this.transit,
    this.budgetSummary,
  });

  final TransitInfo transit;
  final AiBudgetSummary? budgetSummary;

  @override
  Widget build(BuildContext context) {
    final isWalk = transit.mode == 'walk';
    final icon = transit.mode == 'drive'
        ? LucideIcons.car
        : transit.mode == 'transit'
            ? LucideIcons.trainFront
            : LucideIcons.footprints;

    String costTag = '';
    if (isWalk || transit.pricingStatus == 'FREE') {
      costTag = 'Free';
    } else if (transit.pricingStatus == 'UNAVAILABLE' ||
        transit.estimatedCostMinUserMinor == null) {
      costTag = 'Fare unavailable';
    } else if (budgetSummary != null) {
      costTag = budgetSummary!.formatMinorRange(
        transit.estimatedCostMinUserMinor!,
        transit.estimatedCostMaxUserMinor ?? transit.estimatedCostMinUserMinor!,
      );
    }

    final primaryLabel =
        '${transit.effectiveModeLabel} · ${transit.durationMin} min (${transit.formattedDistance}) to next stop';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                icon,
                size: 11,
                color: isWalk
                    ? PlanoraColors.inkMuted
                    : PlanoraColors.accentInk,
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                costTag.isNotEmpty ? '$primaryLabel · $costTag' : primaryLabel,
                softWrap: true,
                style: PlanoraTypography.bodySmall.copyWith(
                  fontSize: 10.5,
                  color: isWalk
                      ? PlanoraColors.inkMuted
                      : PlanoraColors.accentInk,
                  fontWeight: isWalk ? FontWeight.w400 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        if (!isWalk &&
            transit.reason != null &&
            transit.reason!.trim().isNotEmpty) ...[
          const SizedBox(height: 1),
          Padding(
            padding: const EdgeInsets.only(left: 15),
            child: Text(
              transit.reason!.trim(),
              softWrap: true,
              style: PlanoraTypography.bodySmall.copyWith(
                fontSize: 10,
                color: PlanoraColors.inkMuted,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
