import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/theme/planora_assets.dart';
import 'package:planora/features/ask_ai/data/ask_ai_repository.dart';
import 'package:planora/features/ask_ai/presentation/widgets/ask_ai_preference_cards.dart';
import 'package:planora/features/ask_ai/presentation/widgets/trip_overview_budget_card.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/features/profile/domain/user_profile.dart';

void main() {
  group('Travel Preferences Icons & Reply Bubble Formatting', () {
    test('PlanoraAssets.preferenceAsset maps all Profile Travel Preferences to existing assets', () {
      final expectedAssets = <String, String>{
        'Solo': PlanoraAssets.travelPreSolo,
        'Partner / Couple': PlanoraAssets.travelPrePartnerCouple,
        'Friends': PlanoraAssets.icTravelers,
        'Family with Kids': PlanoraAssets.mascotFriends,
        'Cafes & Slow Living': PlanoraAssets.travelPreCafesSlowLiving,
        'Off-Peak Sunrise Spots': PlanoraAssets.travelPreOffPeakSunrise,
        'Early 6 AM Starts': PlanoraAssets.travelPreEarlyStarts,
        'Long Queue Traps': PlanoraAssets.travelPreLongQueue,
        'Heavy Walking (>15k steps)': PlanoraAssets.travelPreHeavyWalking,
        'Halal-Friendly': PlanoraAssets.travelPreHalalFriendly,
        'Vegetarian / Vegan': PlanoraAssets.travelPreVegetarianVegan,
        'No Pork / No Lard': PlanoraAssets.travelPreNoPorkNoLard,
        'Wheelchair Accessible': PlanoraAssets.travelPreWheelchairAccessible,
        'Stroller Friendly': PlanoraAssets.travelPreStrollerFriendly,
        'Nut / Shellfish Allergy': PlanoraAssets.travelPreNutShellfishAllergy,
      };
      for (final entry in expectedAssets.entries) {
        expect(PlanoraAssets.preferenceAsset(entry.key), entry.value);
      }
    });

    test('formatConfirmedPreferencesReply includes all confirmed categories and preserves Avoidance semantics', () {
      final reply = formatConfirmedPreferencesReply(
        interests: const ['Food', 'Culture', 'Relaxation'],
        tripOverrides: const TravelTaste(
          companions: ['Solo'],
          interests: [
            'Local Food',
            'Heritage Walks',
            'Cafes & Slow Living',
            'Food',
            'Culture',
            'Relaxation',
          ],
          avoidances: [
            'Overcrowded Schedules',
            'Early 6 AM Starts',
            'Long Queue Traps',
          ],
          specialNeeds: ['Halal-Friendly'],
          surprises: [],
        ),
      );

      expect(reply, contains('Travel Interests: Food, Culture, Relaxation'));
      expect(
        reply,
        contains('Travel Preferences: Local Food, Heritage Walks, Cafes & Slow Living'),
      );
      expect(
        reply,
        contains('Avoid: Overcrowded Schedules, Early 6 AM Starts, Long Queue Traps'),
      );
      expect(reply, contains('Dietary & Accessibility: Halal-Friendly'));
      // Empty groups are omitted cleanly
      expect(reply, isNot(contains('Extras:')));
    });

    testWidgets(
      'AskAiTravelInterestsCard renders icons for all options and emits full trip overrides on Confirm',
      (tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        List<String>? confirmedInterests;
        TravelTaste? confirmedTaste;

        const profile = TravelTaste(
          companions: ['Solo'],
          interests: ['Local Food', 'Heritage Walks', 'Cafes & Slow Living'],
          avoidances: ['Overcrowded Schedules', 'Early 6 AM Starts'],
          specialNeeds: ['Halal-Friendly'],
          surprises: ['Pop-Up Markets & Festivals'],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: AskAiTravelInterestsCard(
                  initialSelected: const [],
                  profileTaste: profile,
                  onConfirm: (interests, overrides) {
                    confirmedInterests = interests;
                    confirmedTaste = overrides;
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // All preference sections render with Image.asset avatars (zero missing icons)
        expect(find.byKey(const ValueKey('pref-chip-Cafes & Slow Living')), findsOneWidget);
        expect(find.byKey(const ValueKey('pref-chip-Early 6 AM Starts')), findsOneWidget);
        expect(find.byKey(const ValueKey('pref-chip-Halal-Friendly')), findsOneWidget);
        expect(find.byKey(const ValueKey('pref-chip-Wheelchair Accessible')), findsOneWidget);
        expect(find.byType(Image), findsWidgets);

        // Temporarily uncheck "Pop-Up Markets & Festivals" and add "Long Queue Traps"
        final surpriseChip = find.byKey(
          const ValueKey('pref-chip-Pop-Up Markets & Festivals'),
        );
        await tester.ensureVisible(surpriseChip);
        await tester.tap(surpriseChip);
        await tester.pumpAndSettle();

        final queueChip = find.byKey(const ValueKey('pref-chip-Long Queue Traps'));
        await tester.ensureVisible(queueChip);
        await tester.tap(queueChip);
        await tester.pumpAndSettle();

        final confirmBtn = find.byKey(const ValueKey('confirm-interests-btn'));
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(confirmedInterests, containsAll(['Food', 'Culture', 'Relaxation']));
        expect(confirmedTaste, isNotNull);
        expect(confirmedTaste!.surprises, isEmpty);
        expect(
          confirmedTaste!.avoidances,
          containsAll(['Overcrowded Schedules', 'Early 6 AM Starts', 'Long Queue Traps']),
        );
        expect(confirmedTaste!.specialNeeds, contains('Halal-Friendly'));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('TripOverviewBudgetCard — Avoidances & Expandable Transportation Breakdown', () {
    AiRouteCard buildTestCard() {
      return AiRouteCard(
        title: 'Ipoh',
        city: 'Ipoh',
        country: 'Malaysia',
        countryCode: 'MY',
        travelDateMode: TravelDateMode.specificDates,
        startDate: '2026-12-28',
        endDate: '2026-12-30',
        tripDuration: 3,
        days: 3,
        currency: 'MYR',
        totalEstimatedBudgetMinor: 10000,
        travelInterests: const ['Food', 'Culture'],
        confirmedExperiences: const ['Local Food', 'Heritage Walks'],
        confirmedAvoidances: const ['Early 6 AM Starts', 'Overcrowded Schedules'],
        confirmedSpecialNeeds: const ['Halal-Friendly'],
        highlights: const ['Ipoh Old Town'],
        budgetSummary: const AiBudgetSummary(
          userBudgetAmount: 2000,
          userBudgetCurrency: 'MYR',
          budgetType: 'PER_PERSON',
          groupSize: 1,
          budgetInUSD: 450,
          destinationCurrency: 'MYR',
          estimatedTotalUsd: 22.5,
          estimatedTotalDestinationMinor: 10000,
          estimatedTotalUserCurrencyMinor: 10000,
          estimatedMinUserCurrencyMinor: 8000,
          estimatedMaxUserCurrencyMinor: 12000,
          remainingUserCurrencyMinor: 190000,
          remainingMinUserCurrencyMinor: 188000,
          remainingMaxUserCurrencyMinor: 192000,
          budgetStatus: 'INCOMPLETE_ESTIMATE',
          isPartialEstimate: true,
          missingPriceCount: 1,
          missingPriceItems: ['Han Chin Pet Soo → Kek Lok Tong (Ride-hailing / Taxi)'],
          categoryBreakdown: [
            AiBudgetCategoryBreakdown(
              key: 'ATTRACTIONS',
              label: 'Attractions',
              minUserCurrencyMinor: 3000,
              maxUserCurrencyMinor: 5000,
            ),
            AiBudgetCategoryBreakdown(
              key: 'FOOD',
              label: 'Food & Beverages',
              minUserCurrencyMinor: 5000,
              maxUserCurrencyMinor: 7000,
            ),
            AiBudgetCategoryBreakdown(
              key: 'TRANSPORTATION',
              label: 'Transportation',
              minUserCurrencyMinor: 0,
              maxUserCurrencyMinor: 0,
              itemCount: 2,
              pricedItemCount: 1,
              missingPriceCount: 1,
              note: '1 item lacks verified pricing.',
            ),
          ],
          transportSegments: [
            AiTransportSegment(
              dayIndex: 1,
              fromTitle: 'Concubine Lane',
              toTitle: 'Restoran Ipoh Kong Heng',
              mode: 'walk',
              modeLabel: 'Walk',
              distanceM: 120,
              durationMin: 2,
              estimatedCostMinUserMinor: 0,
              estimatedCostMaxUserMinor: 0,
              costScope: 'FREE',
              pricingStatus: 'FREE',
              reason: 'Short 120 m walk (2 min) between nearby stops.',
              sourceMethod: 'Geoapify Routing (walk)',
            ),
            AiTransportSegment(
              dayIndex: 1,
              fromTitle: 'Han Chin Pet Soo',
              toTitle: 'Kek Lok Tong',
              mode: 'drive',
              modeLabel: 'Ride-hailing / Taxi',
              distanceM: 6400,
              durationMin: 14,
              costScope: 'PER_VEHICLE',
              pricingStatus: 'UNAVAILABLE',
              reason: 'Rain expected — ride-hailing recommended.',
              sourceMethod: 'Geoapify Routing (drive) · Live fare not verified',
            ),
          ],
          exchangeRateProvider: 'frankfurter',
          exchangeRateFetchedAt: '2026-12-24T00:00:00Z',
          usdToDestinationRate: 4.44,
          baseToUsdRate: 0.225,
        ),
        stops: const [],
      );
    }

    testWidgets(
      'Renders "Avoid:" prefix on avoidances and expands Transportation segments cleanly on Mobile (390px)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: TripOverviewBudgetCard(card: buildTestCard()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Avoidance semantics strictly preserved
        expect(find.text('Avoid: Early 6 AM Starts'), findsOneWidget);
        expect(find.text('Avoid: Overcrowded Schedules'), findsOneWidget);
        expect(find.text('Halal-Friendly'), findsOneWidget);

        // Expand Budget Breakdown -> Expand Transportation
        await tester.tap(find.byKey(const ValueKey('route-card-budget-breakdown-toggle')));
        await tester.pumpAndSettle();

        final transportToggle = find.byKey(const ValueKey('transport-breakdown-toggle'));
        expect(transportToggle, findsOneWidget);
        await tester.ensureVisible(transportToggle);
        await tester.tap(transportToggle);
        await tester.pumpAndSettle();

        expect(find.textContaining('Day 1 · Concubine Lane → Restoran Ipoh Kong Heng'), findsOneWidget);
        expect(find.textContaining('Day 1 · Han Chin Pet Soo → Kek Lok Tong'), findsOneWidget);
        expect(find.text('Free'), findsWidgets);
        expect(find.text('Price Unavailable'), findsWidgets);
        expect(find.textContaining('Geoapify Routing (drive)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
