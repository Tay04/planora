import { describe, expect, it } from 'vitest';
import { evaluateTravelPlanningTurn } from '../services/ai/planningEngine.js';
import { createEmptyPlanningState } from '../services/ai/schemas.js';

const fixedNow = new Date('2026-12-10T00:00:00Z');

describe('Intelligent Travel Information Collection & Validation Engine', () => {
  it('asks for destination when missing and never defaults to Singapore', async () => {
    const res = await evaluateTravelPlanningTurn({
      request: { prompt: 'Help me plan a trip', history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(res.isComplete).toBe(false);
    expect(res.state.destination).toBeNull();
    expect(res.state.currentQuestion).toBe('destination');
  });

  it('asks which city when user enters a country only ("Japan")', async () => {
    const res = await evaluateTravelPlanningTurn({
      request: { prompt: 'Help me plan a trip. I want to visit Japan.', history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(res.isComplete).toBe(false);
    expect(res.state.pendingCountryOnly).toBe('Japan');
    expect(res.state.currentQuestion).toBe('destinationCity');
    expect(res.followUpMessage).toContain('Which city in Japan');
  });

  it('offers Specific Dates vs Flexible Duration when no dates/duration are provided', async () => {
    const res = await evaluateTravelPlanningTurn({
      request: { prompt: 'I want to visit Tokyo', history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(res.isComplete).toBe(false);
    expect(res.state.destination).toBe('Tokyo, Japan');
    expect(res.state.currentQuestion).toBe('travelDateMode');
    expect(res.uiAction).toBe('DATE_MODE_SELECTOR');
    expect(res.followUpMessage).toContain('specific travel dates');
  });

  it('validates Flexible Duration expressions ("5 days", "two weeks", "1 day", "30 days", "one month", invalid 0/-5/31/2.5)', async () => {
    const base = createEmptyPlanningState('conv-1', 'uid-1');
    base.destination = 'Tokyo, Japan';
    base.countryCode = 'JP';
    base.destinationCurrency = 'JPY';
    base.travelDateMode = 'FLEXIBLE_DURATION';
    base.currentQuestion = 'tripDuration';

    const r5 = await evaluateTravelPlanningTurn({
      request: { prompt: '5 days', planningState: base, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(r5.state.travelDateMode).toBe('FLEXIBLE_DURATION');
    expect(r5.state.startDate).toBeNull();
    expect(r5.state.endDate).toBeNull();
    expect(r5.state.tripDuration).toBe(5);

    const r2w = await evaluateTravelPlanningTurn({
      request: { prompt: 'Two weeks', planningState: base, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(r2w.state.tripDuration).toBe(14);

    const r1 = await evaluateTravelPlanningTurn({
      request: { prompt: '1 day', planningState: base, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(r1.state.tripDuration).toBe(1);

    const r30 = await evaluateTravelPlanningTurn({
      request: { prompt: '30 days', planningState: base, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(r30.state.tripDuration).toBe(30);

    // "One month" asks for explicit confirmation of 30 days rather than silently setting it
    const rMonth = await evaluateTravelPlanningTurn({
      request: { prompt: 'One month', planningState: base, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(rMonth.state.pendingDurationConfirmation).toBe(30);
    expect(rMonth.state.tripDuration).toBeNull();
    expect(rMonth.followUpMessage).toContain('30 days');

    // Invalid durations: 0, -5, 31, 2.5
    for (const bad of ['0 days', '-5 days', '31 days', '2.5 days']) {
      const rBad = await evaluateTravelPlanningTurn({
        request: { prompt: bad, planningState: base, history: [] },
        userId: 'uid-1',
        now: fixedNow,
      });
      expect(rBad.state.validationStatus).toBe('INVALID');
      expect(rBad.state.tripDuration).toBeNull();
    }
  });

  it('validates Specific Dates: same-day=1, rejects past, reversed, and >30 days', async () => {
    const base = createEmptyPlanningState('conv-2', 'uid-1');
    base.destination = 'Tokyo, Japan';
    base.countryCode = 'JP';
    base.destinationCurrency = 'JPY';
    base.travelDateMode = 'SPECIFIC_DATES';
    base.currentQuestion = 'specificDates';

    // Same start & end -> valid 1 day
    const sameDay = await evaluateTravelPlanningTurn({
      request: {
        prompt: '2027-01-15 to 2027-01-15',
        planningState: base,
        history: [],
      },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(sameDay.state.tripDuration).toBe(1);
    expect(sameDay.state.startDate).toBe('2027-01-15');
    expect(sameDay.state.endDate).toBe('2027-01-15');

    // Past date -> rejected
    const past = await evaluateTravelPlanningTurn({
      request: {
        prompt: '2025-01-15 to 2025-01-20',
        planningState: base,
        history: [],
      },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(past.state.validationStatus).toBe('INVALID');
    expect(past.state.startDate).toBeNull();

    // End before start -> rejected
    const reversed = await evaluateTravelPlanningTurn({
      request: {
        prompt: '2027-01-20 to 2027-01-15',
        planningState: base,
        history: [],
      },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(reversed.state.validationStatus).toBe('INVALID');

    // Exceeds 30 days -> rejected
    const tooLong = await evaluateTravelPlanningTurn({
      request: {
        prompt: '2027-01-01 to 2027-02-15',
        planningState: base,
        history: [],
      },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(tooLong.state.validationStatus).toBe('INVALID');
  });

  it('parses natural language group size, rejects irrelevant answers, and handles negative budget', async () => {
    const base = createEmptyPlanningState('conv-3', 'uid-1');
    base.destination = 'Tokyo, Japan';
    base.countryCode = 'JP';
    base.destinationCurrency = 'JPY';
    base.travelDateMode = 'FLEXIBLE_DURATION';
    base.tripDuration = 5;
    base.currentQuestion = 'groupSize';

    // Irrelevant answer ("Tomorrow") does NOT corrupt groupSize
    const irrelevant = await evaluateTravelPlanningTurn({
      request: { prompt: 'Tomorrow', planningState: base, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(irrelevant.state.groupSize).toBeNull();
    expect(irrelevant.state.generationStatus).toBe('INVALID_INPUT');
    expect(irrelevant.followUpMessage).toContain('number of travellers');

    // Solo -> 1
    const solo = await evaluateTravelPlanningTurn({
      request: { prompt: 'Solo', planningState: base, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(solo.state.groupSize).toBe(1);

    // Me and 3 friends -> 4
    const friends = await evaluateTravelPlanningTurn({
      request: { prompt: 'Me and 3 friends', planningState: base, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(friends.state.groupSize).toBe(4);

    // Negative budget -> rejected
    const badBudget = await evaluateTravelPlanningTurn({
      request: { prompt: '-500', planningState: friends.state, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(badBudget.state.budgetAmount).toBeNull();
    expect(badBudget.state.validationStatus).toBe('INVALID');
  });

  it('extracts ALL fields from one single-turn sentence and detects MYR explicit vs JPY destination currency', async () => {
    const res = await evaluateTravelPlanningTurn({
      request: {
        prompt:
          'I want to spend 5 days in Tokyo with my boyfriend. My budget is RM3,000 per person, and I love food and shopping.',
        history: [],
      },
      userId: 'uid-1',
      now: fixedNow,
    });

    expect(res.isComplete).toBe(true);
    expect(res.state.destination).toBe('Tokyo, Japan');
    expect(res.state.travelDateMode).toBe('FLEXIBLE_DURATION');
    expect(res.state.startDate).toBeNull();
    expect(res.state.endDate).toBeNull();
    expect(res.state.tripDuration).toBe(5);
    expect(res.state.groupSize).toBe(2);
    expect(res.state.budgetAmount).toBe(3000);
    expect(res.state.budgetCurrency).toBe('MYR');
    expect(res.state.budgetCurrencySource).toBe('USER_EXPLICIT');
    expect(res.state.destinationCurrency).toBe('JPY');
    expect(res.state.budgetType).toBe('PER_PERSON');
    expect(res.state.travelInterests).toEqual(['Food']);
    expect(res.state.additionalPreferences).toContain('Shopping');
  });

  it('re-infers destination currency when destination changes, while preserving user-explicit currency', async () => {
    // 1. Inferred currency updates on destination change
    const inferredState = createEmptyPlanningState('conv-4', 'uid-1');
    inferredState.destination = 'Tokyo, Japan';
    inferredState.countryCode = 'JP';
    inferredState.destinationCurrency = 'JPY';
    inferredState.budgetAmount = 100000;
    inferredState.budgetCurrency = 'JPY';
    inferredState.budgetCurrencySource = 'DESTINATION_INFERRED';

    const movedToSeoul = await evaluateTravelPlanningTurn({
      request: { prompt: 'Actually let us go to Seoul instead', planningState: inferredState, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(movedToSeoul.state.destination).toBe('Seoul, South Korea');
    expect(movedToSeoul.state.budgetCurrency).toBe('KRW');

    // 2. Explicit user currency (MYR) stays MYR even when destination changes
    const explicitState = {
      ...inferredState,
      budgetAmount: 3000,
      budgetCurrency: 'MYR',
      budgetCurrencySource: 'USER_EXPLICIT' as const,
    };
    const movedExplicit = await evaluateTravelPlanningTurn({
      request: { prompt: 'Switch destination to Paris', planningState: explicitState, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(movedExplicit.state.destination).toBe('Paris, France');
    expect(movedExplicit.state.destinationCurrency).toBe('EUR');
    expect(movedExplicit.state.budgetCurrency).toBe('MYR');
  });

  it('parses natural budget phrases (3k for group, 3k for a group, 3000 for group, 1.5k per person, RM3k for everyone, SGD 2.5k each, Around RM5k total) and asks warm currency follow-up', async () => {
    const baseState = () => {
      const s = createEmptyPlanningState('conv-budget-nlu', 'uid-1');
      s.destination = 'Kuala Lumpur, Malaysia';
      s.countryCode = 'MY';
      s.destinationCurrency = 'MYR';
      s.travelDateMode = 'FLEXIBLE_DURATION';
      s.tripDuration = 3;
      s.groupSize = 2;
      s.currentQuestion = 'budgetAmount';
      return s;
    };

    // Row 1-3: "3k for group", "3k for a group", "3000 for group" -> 3000 TOTAL_GROUP + warm currency prompt
    for (const phrase of ['3k for group', '3k for a group', '3000 for group']) {
      const res = await evaluateTravelPlanningTurn({
        request: { prompt: phrase, planningState: baseState(), history: [] },
        userId: 'uid-1',
        now: fixedNow,
      });
      expect(res.state.budgetAmount).toBe(3000);
      expect(res.state.budgetType).toBe('TOTAL_GROUP');
      expect(res.state.budgetCurrency).toBeNull();
      expect(res.state.currentQuestion).toBe('budgetCurrency');
      expect(res.uiAction).toBe('CURRENCY_CONFIRM_SELECTOR');
      expect(res.followUpMessage).toBe(
        'Got it! Your total group budget is 3,000. Which currency would you like to use?',
      );
    }

    // Row 4: "1.5k per person" -> 1500 PER_PERSON + warm currency prompt
    const pp = await evaluateTravelPlanningTurn({
      request: { prompt: '1.5k per person', planningState: baseState(), history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(pp.state.budgetAmount).toBe(1500);
    expect(pp.state.budgetType).toBe('PER_PERSON');
    expect(pp.state.budgetCurrency).toBeNull();
    expect(pp.state.currentQuestion).toBe('budgetCurrency');
    expect(pp.followUpMessage).toBe(
      'Got it! Your per-person budget is 1,500. Which currency would you like to use?',
    );

    // Row 5: "RM3k for everyone" -> 3000 MYR TOTAL_GROUP (moves directly to travelInterests!)
    const rmEveryone = await evaluateTravelPlanningTurn({
      request: { prompt: 'RM3k for everyone', planningState: baseState(), history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(rmEveryone.state.budgetAmount).toBe(3000);
    expect(rmEveryone.state.budgetCurrency).toBe('MYR');
    expect(rmEveryone.state.budgetType).toBe('TOTAL_GROUP');
    expect(rmEveryone.state.currentQuestion).toBe('travelInterests');

    // Row 6: "SGD 2.5k each" -> 2500 SGD PER_PERSON
    const sgdEach = await evaluateTravelPlanningTurn({
      request: { prompt: 'SGD 2.5k each', planningState: baseState(), history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(sgdEach.state.budgetAmount).toBe(2500);
    expect(sgdEach.state.budgetCurrency).toBe('SGD');
    expect(sgdEach.state.budgetType).toBe('PER_PERSON');
    expect(sgdEach.state.currentQuestion).toBe('travelInterests');

    // Row 7: "Around RM5k total" -> 5000 MYR TOTAL_GROUP
    const aroundTotal = await evaluateTravelPlanningTurn({
      request: { prompt: 'Around RM5k total', planningState: baseState(), history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(aroundTotal.state.budgetAmount).toBe(5000);
    expect(aroundTotal.state.budgetCurrency).toBe('MYR');
    expect(aroundTotal.state.budgetType).toBe('TOTAL_GROUP');
    expect(aroundTotal.state.currentQuestion).toBe('travelInterests');
  });

  it('returns ZERO duplicate suggestion chips when uiAction is BUDGET_TYPE_SELECTOR', async () => {
    const s = createEmptyPlanningState('conv-budget-type-dedup', 'uid-1');
    s.destination = 'Kuala Lumpur, Malaysia';
    s.countryCode = 'MY';
    s.destinationCurrency = 'MYR';
    s.travelDateMode = 'FLEXIBLE_DURATION';
    s.tripDuration = 3;
    s.groupSize = 2;
    s.currentQuestion = 'budgetAmount';

    const res = await evaluateTravelPlanningTurn({
      request: { prompt: 'MYR 3000', planningState: s, history: [] },
      userId: 'uid-1',
      now: fixedNow,
    });
    expect(res.state.currentQuestion).toBe('budgetType');
    expect(res.uiAction).toBe('BUDGET_TYPE_SELECTOR');
    expect(res.suggestions).toEqual([]);
  });
});
