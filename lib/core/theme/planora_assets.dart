/// Centralized typed asset paths for the Planora UI Asset Pack (59 assets).
abstract final class PlanoraAssets {
  // Branding
  static const String appIcon = 'assets/branding/app_icon.png';
  static const String brandSymbol = 'assets/branding/brand_symbol.png';
  static const String planoraLogo = 'assets/branding/planora_logo.png';

  // Mascots (Pip the Otter)
  static const String mascotAi = 'assets/mascots/mascot_ai.png';
  static const String mascotBudget = 'assets/mascots/mascot_budget.png';
  static const String mascotExplorer = 'assets/mascots/mascot_explorer.png';
  static const String mascotFriends = 'assets/mascots/mascot_friends.png';
  static const String mascotPlanning = 'assets/mascots/mascot_planning.png';
  static const String mascotSuccess = 'assets/mascots/mascot_success.png';
  static const String mascotThinking = 'assets/mascots/mascot_thinking.png';
  static const String mascotWelcome = 'assets/mascots/mascot_welcome.png';

  // Hero Illustrations
  static const String heroAskAi = 'assets/illustrations/hero_ask_ai.webp';
  static const String heroCollaboration =
      'assets/illustrations/hero_collaboration.webp';
  static const String heroCreateTrip =
      'assets/illustrations/hero_create_trip.webp';
  static const String heroExpenses = 'assets/illustrations/hero_expenses.webp';
  static const String heroHome = 'assets/illustrations/hero_home.webp';
  static const String heroProfile = 'assets/illustrations/hero_profile.webp';

  // Bottom Navigation Icons
  static const String navPlans = 'assets/icons/navigation/nav_plans.png';
  static const String navExpenses = 'assets/icons/navigation/nav_expenses.png';
  static const String navAskAi = 'assets/icons/navigation/nav_ask_ai.png';
  static const String navMy = 'assets/icons/navigation/nav_my.png';

  // Feature Icons
  static const String icBudget = 'assets/icons/features/ic_budget.png';
  static const String icCalendar = 'assets/icons/features/ic_calendar.png';
  static const String icCurrency = 'assets/icons/features/ic_currency.png';
  static const String icDestination =
      'assets/icons/features/ic_destination.png';
  static const String icEarth = 'assets/icons/features/ic_earth.png';
  static const String icInterests = 'assets/icons/features/ic_interests.png';
  static const String icJoinTrip = 'assets/icons/features/ic_join_trip.png';
  static const String icRoute = 'assets/icons/features/ic_route.png';
  static const String icSplitBill = 'assets/icons/features/ic_split_bill.png';
  static const String icTravelers = 'assets/icons/features/ic_travelers.png';
  static const String icWeather = 'assets/icons/features/ic_weather.png';

  // Travel Interest Icons
  static const String interestAdventure =
      'assets/icons/interests/interest_adventure.png';
  static const String interestCulture =
      'assets/icons/interests/interest_culture.png';
  static const String interestFood = 'assets/icons/interests/interest_food.png';
  static const String interestNightlife =
      'assets/icons/interests/interest_nightlife.png';
  static const String interestRelaxation =
      'assets/icons/interests/interest_relaxation.png';

  // Travel Preferences Custom Icons (assets/travel_pre/)
  static const String travelPreSolo = 'assets/travel_pre/solo.png';
  static const String travelPrePartnerCouple =
      'assets/travel_pre/partner_couple.png';
  static const String travelPreCafesSlowLiving =
      'assets/travel_pre/cafes_slow_living.png';
  static const String travelPreOffPeakSunrise =
      'assets/travel_pre/off_peak_sunrise.png';
  static const String travelPreEarlyStarts =
      'assets/travel_pre/early_starts.png';
  static const String travelPreLongQueue = 'assets/travel_pre/long_queue.png';
  static const String travelPreHeavyWalking =
      'assets/travel_pre/heavy_walking.png';
  static const String travelPreHalalFriendly =
      'assets/travel_pre/halal_friendly.png';
  static const String travelPreVegetarianVegan =
      'assets/travel_pre/vegetarian_vegan.png';
  static const String travelPreNoPorkNoLard =
      'assets/travel_pre/no_pork_no_lard.png';
  static const String travelPreWheelchairAccessible =
      'assets/travel_pre/wheelchair_accessible.png';
  static const String travelPreStrollerFriendly =
      'assets/travel_pre/troller_friendly.png';
  static const String travelPreNutShellfishAllergy =
      'assets/travel_pre/nut_shellfish_allergy.png';

  // Expense Category Icons
  static const String expenseActivity =
      'assets/icons/expenses/expense_activity.png';
  static const String expenseFood = 'assets/icons/expenses/expense_food.png';
  static const String expenseHotel = 'assets/icons/expenses/expense_hotel.png';
  static const String expenseOthers =
      'assets/icons/expenses/expense_others.png';
  static const String expenseShopping =
      'assets/icons/expenses/expense_shopping.png';
  static const String expenseTransport =
      'assets/icons/expenses/expense_transport.png';

  // Map Markers
  static const String markerAttraction = 'assets/maps/marker_attraction.png';
  static const String markerEnd = 'assets/maps/marker_end.png';
  static const String markerFood = 'assets/maps/marker_food.png';
  static const String markerHotel = 'assets/maps/marker_hotel.png';
  static const String markerStart = 'assets/maps/marker_start.png';

  // Empty & Feedback State Illustrations
  static const String emptyChat = 'assets/states/empty_chat.png';
  static const String emptyExpenses = 'assets/states/empty_expenses.png';
  static const String emptySearch = 'assets/states/empty_search.png';
  static const String emptyTrips = 'assets/states/empty_trips.png';
  static const String stateError = 'assets/states/state_error.png';
  static const String stateSuccess = 'assets/states/state_success.png';

  // Decorations
  static const String decoAirplane = 'assets/decorations/deco_airplane.png';
  static const String decoCloud = 'assets/decorations/deco_cloud.png';
  static const String decoCompass = 'assets/decorations/deco_compass.png';
  static const String decoPostcard = 'assets/decorations/deco_postcard.png';
  static const String decoSparkles = 'assets/decorations/deco_sparkles.png';
  static const String decoStamp = 'assets/decorations/deco_stamp.png';

  /// Maps an expense category string to its matching Planora PNG asset.
  static String expenseCategoryAsset(String category) {
    final key = category.trim().toLowerCase();
    return switch (key) {
      'food' || 'dining' || 'cafe' => expenseFood,
      'transport' || 'transit' || 'flight' || 'airport' => expenseTransport,
      'stay' || 'hotel' || 'lodging' => expenseHotel,
      'shopping' => expenseShopping,
      'activities' || 'activity' || 'tickets' => expenseActivity,
      _ => expenseOthers,
    };
  }

  /// Maps a travel interest name to its matching Planora PNG asset.
  static String interestAsset(String interest) {
    final key = interest.trim().toLowerCase();
    if (key.contains('food') || key.contains('dining') || key.contains('chef')) {
      return interestFood;
    }
    if (key.contains('culture') ||
        key.contains('heritage') ||
        key.contains('landmark') ||
        key.contains('museum')) {
      return interestCulture;
    }
    if (key.contains('adventure') ||
        key.contains('nature') ||
        key.contains('hik')) {
      return interestAdventure;
    }
    if (key.contains('night') || key.contains('market')) {
      return interestNightlife;
    }
    if (key.contains('cafe') || key.contains('slow')) {
      return travelPreCafesSlowLiving;
    }
    if (key.contains('relax') ||
        key.contains('wellness') ||
        key.contains('beach')) {
      return interestRelaxation;
    }
    if (key.contains('shop') || key.contains('craft')) {
      return expenseShopping;
    }
    return icInterests;
  }

  /// Maps ANY Travel Preferences option (Companions, Travel Experiences/Interests,
  /// Surprises, Avoidances & Pacing, Dietary & Accessibility) to its exact
  /// existing Planora asset so Profile and Ask AI stay 100% visually consistent.
  static String preferenceAsset(String option) {
    final key = option.trim().toLowerCase();
    // Companions
    if (key == 'solo') return travelPreSolo;
    if (key.contains('partner') || key.contains('couple')) {
      return travelPrePartnerCouple;
    }
    if (key == 'friends' || key.contains('solo & friends')) return icTravelers;
    if (key.contains('family') || key.contains('kid')) return mascotFriends;

    // Travel Experiences & Core Interests
    if (key.contains('cafe') || key.contains('slow living')) {
      return travelPreCafesSlowLiving;
    }
    if (key.contains('local chef')) return expenseFood;
    if (key.contains('food') || key.contains('dining')) return interestFood;
    if (key.contains('heritage') || key.contains('culture')) {
      return interestCulture;
    }
    if (key.contains('nature') || key.contains('hik') || key.contains('adventure')) {
      return interestAdventure;
    }
    if (key.contains('nightlife') || key.contains('night')) {
      return interestNightlife;
    }
    if (key.contains('shopping') || key.contains('craft')) {
      return expenseShopping;
    }
    if (key.contains('wellness') ||
        key.contains('beach') ||
        key.contains('relax')) {
      return interestRelaxation;
    }

    // Surprises & Extras
    if (key.contains('hidden') || key.contains('gem')) return decoCompass;
    if (key.contains('sunrise') || key.contains('off-peak')) {
      return travelPreOffPeakSunrise;
    }
    if (key.contains('pop-up') || key.contains('festival')) return decoSparkles;
    if (key.contains('scenic') || key.contains('detour')) return icRoute;

    // Avoidances & Pacing
    if (key.contains('overcrowded') || key.contains('schedule')) {
      return icCalendar;
    }
    if (key.contains('early') || key.contains('6 am')) {
      return travelPreEarlyStarts;
    }
    if (key.contains('queue')) return travelPreLongQueue;
    if (key.contains('heavy walking') || key.contains('15k')) {
      return travelPreHeavyWalking;
    }
    if (key.contains('overpriced') || key.contains('tourist trap')) {
      return icBudget;
    }

    // Dietary & Accessibility
    if (key.contains('halal')) return travelPreHalalFriendly;
    if (key.contains('vegetarian') || key.contains('vegan')) {
      return travelPreVegetarianVegan;
    }
    if (key.contains('pork') || key.contains('lard')) {
      return travelPreNoPorkNoLard;
    }
    if (key.contains('wheelchair')) return travelPreWheelchairAccessible;
    if (key.contains('stroller')) return travelPreStrollerFriendly;
    if (key.contains('nut') || key.contains('shellfish') || key.contains('allergy')) {
      return travelPreNutShellfishAllergy;
    }

    return interestAsset(option);
  }

  /// Maps an itinerary stop category to a matching Planora PNG asset.
  static String stopCategoryAsset(String category) {
    final key = category.trim().toLowerCase();
    return switch (key) {
      'dining' || 'food' || 'cafe' => interestFood,
      'landmark' || 'heritage' || 'museum' || 'district' => interestCulture,
      'nature' || 'park' || 'adventure' => interestAdventure,
      'nightlife' => interestNightlife,
      'relaxation' || 'spa' || 'beach' => interestRelaxation,
      'hotel' || 'stay' => expenseHotel,
      'airport' || 'transit' || 'transport' => expenseTransport,
      'shopping' => expenseShopping,
      _ => icDestination,
    };
  }

  /// Maps a trip title/destination to an illustrative thumbnail icon matching
  /// the Plan Hub & Expense Hub cards.
  static String tripThumbnailAsset(String title, String destination) {
    final combined = '$title $destination'.toLowerCase();
    if (combined.contains('food') ||
        combined.contains('culinary') ||
        combined.contains('ramen') ||
        combined.contains('penang')) {
      return interestFood;
    }
    if (combined.contains('beach') ||
        combined.contains('relax') ||
        combined.contains('slow') ||
        combined.contains('island')) {
      return interestRelaxation;
    }
    if (combined.contains('nature') ||
        combined.contains('hike') ||
        combined.contains('mountain')) {
      return interestAdventure;
    }
    return interestCulture;
  }

  /// Maps a map stop index & category to the custom map pin asset.
  static String mapMarkerAsset({
    required int index,
    required int total,
    required String category,
  }) {
    if (index == 0) return markerStart;
    if (index == total - 1 && total > 1) return markerEnd;
    final key = category.trim().toLowerCase();
    if (key == 'dining' || key == 'food' || key == 'cafe') return markerFood;
    if (key == 'hotel' || key == 'stay') return markerHotel;
    return markerAttraction;
  }
}
