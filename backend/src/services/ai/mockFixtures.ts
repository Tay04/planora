import type { LlmItineraryOutput, TravelPlanningState } from './schemas.js';

interface MockStopTemplate {
  title: string;
  category: string;
  startTime: string;
  endTime: string;
  note: string;
  address: string;
  lat: number;
  lng: number;
  estimatedCostUsd: number;
  requiresAdvanceBooking?: boolean;
}

const DESTINATION_POOLS: Record<string, MockStopTemplate[]> = {
  tokyo: [
    {
      title: 'Senso-ji Temple & Nakamise Street',
      category: 'Culture',
      startTime: '09:00',
      endTime: '11:00',
      note: 'Tokyo\'s oldest Buddhist temple with traditional craft and snack stalls along the approach.',
      address: '2-3-1 Asakusa, Taito City, Tokyo',
      lat: 35.7148,
      lng: 139.7967,
      estimatedCostUsd: 12,
    },
    {
      title: 'Tsukiji Outer Market Food Walk',
      category: 'Food',
      startTime: '11:45',
      endTime: '13:30',
      note: 'Fresh tamagoyaki, grilled seafood skewers, and matcha tastings across lively market lanes.',
      address: '4-16-2 Tsukiji, Chuo City, Tokyo',
      lat: 35.6655,
      lng: 139.7707,
      estimatedCostUsd: 26,
    },
    {
      title: 'Meiji Jingu Shrine & Yoyogi Park',
      category: 'Relaxation',
      startTime: '14:30',
      endTime: '16:30',
      note: 'Peaceful forested Shinto shrine tucked beside Harajuku\'s walking promenades.',
      address: '1-1 Yoyogikamizonocho, Shibuya City, Tokyo',
      lat: 35.6764,
      lng: 139.6993,
      estimatedCostUsd: 5,
    },
    {
      title: 'Shibuya Sky & Omoide Yokocho',
      category: 'Nightlife',
      startTime: '17:30',
      endTime: '20:30',
      note: 'Panoramic sunset deck followed by charcoal yakitori alleyways in Shinjuku.',
      address: '2-24-12 Shibuya, Shibuya City, Tokyo',
      lat: 35.6584,
      lng: 139.7022,
      estimatedCostUsd: 42,
      requiresAdvanceBooking: true,
    },
    {
      title: 'teamLab Borderless Azabudai',
      category: 'Culture',
      startTime: '10:00',
      endTime: '12:00',
      note: 'Immersive digital art museum — timed entry slots often sell out days in advance.',
      address: 'Azabudai Hills Garden Plaza B, Minato City, Tokyo',
      lat: 35.6606,
      lng: 139.7405,
      estimatedCostUsd: 32,
      requiresAdvanceBooking: true,
    },
    {
      title: 'Yanaka Ginza Heritage Stroll',
      category: 'Food',
      startTime: '13:30',
      endTime: '15:30',
      note: 'Old-Tokyo neighborhood shopping street famous for menchi-katsu and artisan tea shops.',
      address: '3-13-1 Yanaka, Taito City, Tokyo',
      lat: 35.7276,
      lng: 139.7656,
      estimatedCostUsd: 18,
    },
  ],
  seoul: [
    {
      title: 'Gyeongbokgung Palace & Bukchon Hanok Village',
      category: 'Culture',
      startTime: '09:30',
      endTime: '12:00',
      note: 'Joseon-era royal palace followed by historic courtyard alleys in Bukchon.',
      address: '161 Sajik-ro, Jongno-gu, Seoul',
      lat: 37.5796,
      lng: 126.9770,
      estimatedCostUsd: 8,
    },
    {
      title: 'Gwangjang Market Street Food Hall',
      category: 'Food',
      startTime: '12:30',
      endTime: '14:00',
      note: 'Crisp bindaetteok mung bean pancakes, knife-cut noodles, and mayak gimbap.',
      address: '88 Changgyeonggung-ro, Jongno-gu, Seoul',
      lat: 37.5700,
      lng: 126.9997,
      estimatedCostUsd: 18,
    },
    {
      title: 'Seongsu-dong Roasteries & Design Studios',
      category: 'Relaxation',
      startTime: '15:00',
      endTime: '17:30',
      note: 'Converted brick warehouses housing specialty coffee bars and indie boutiques.',
      address: 'Seongsu-dong, Seongdong-gu, Seoul',
      lat: 37.5446,
      lng: 127.0560,
      estimatedCostUsd: 20,
    },
  ],
  penang: [
    {
      title: 'Armenian Street & Heritage Murals',
      category: 'Culture',
      startTime: '09:00',
      endTime: '10:30',
      note: 'UNESCO-listed shophouse lanes, clan jetties, and morning shade walks.',
      address: 'Lebuh Armenian, George Town, Penang',
      lat: 5.4149,
      lng: 100.3372,
      estimatedCostUsd: 4,
    },
    {
      title: 'Khoo Kongsi Clanhouse',
      category: 'Culture',
      startTime: '10:45',
      endTime: '12:00',
      note: 'Intricately carved Hokkien clanhouse with historic granite courtyards.',
      address: '18 Cannon Square, George Town, Penang',
      lat: 5.4141,
      lng: 100.3364,
      estimatedCostUsd: 5,
    },
    {
      title: 'Chulia Street Night Hawker Walk',
      category: 'Food',
      startTime: '18:00',
      endTime: '20:00',
      note: 'Char Kway Teow, Wantan Mee, and Penang Assam Laksa stalls.',
      address: 'Lebuh Chulia, George Town, Penang',
      lat: 5.4184,
      lng: 100.3365,
      estimatedCostUsd: 12,
    },
  ],
  singapore: [
    {
      title: 'Maxwell Food Centre',
      category: 'Food',
      startTime: '09:30',
      endTime: '10:45',
      note: 'Classic Hainanese chicken rice and traditional kopi before lunch crowds.',
      address: '1 Kadayanallur St, Singapore',
      lat: 1.2803,
      lng: 103.8448,
      estimatedCostUsd: 10,
    },
    {
      title: 'Buddha Tooth Relic Temple',
      category: 'Culture',
      startTime: '11:00',
      endTime: '12:15',
      note: 'Tang-dynasty inspired temple with peaceful rooftop orchid garden.',
      address: '288 South Bridge Rd, Singapore',
      lat: 1.2815,
      lng: 103.8443,
      estimatedCostUsd: 0,
    },
    {
      title: 'National Gallery Singapore',
      category: 'Culture',
      startTime: '13:30',
      endTime: '15:30',
      note: 'Southeast Asian art housed inside the restored City Hall.',
      address: "1 St Andrew's Rd, Singapore",
      lat: 1.2903,
      lng: 103.8515,
      estimatedCostUsd: 16,
    },
    {
      title: 'Gardens by the Bay Supertree Grove',
      category: 'Relaxation',
      startTime: '17:30',
      endTime: '19:45',
      note: 'Waterfront botanical walk leading into the evening light show.',
      address: '18 Marina Gardens Dr, Singapore',
      lat: 1.2820,
      lng: 103.8639,
      estimatedCostUsd: 24,
      requiresAdvanceBooking: true,
    },
  ],
};

/**
 * Deterministic dev/test itinerary fixture used ONLY when `AI_MOCK_MODE=true`.
 * Respects the exact validated `TravelPlanningState` (never hardcodes Singapore or fake dates).
 */
export function buildMockItineraryFromState(
  state: TravelPlanningState,
): LlmItineraryOutput {
  const dest = state.destination ?? 'Selected Destination';
  const days = state.tripDuration ?? 3;
  const lower = dest.toLowerCase();

  const matchedKey = Object.keys(DESTINATION_POOLS).find((k) => lower.includes(k));
  const pool = matchedKey ? DESTINATION_POOLS[matchedKey]! : null;

  const stops: LlmItineraryOutput['routeCard']['stops'] = [];
  const interests = state.travelInterests.length > 0 ? state.travelInterests : ['Culture', 'Food'];

  for (let day = 1; day <= days; day++) {
    const stopsPerDay = days > 10 ? 2 : 3;
    for (let slot = 0; slot < stopsPerDay; slot++) {
      const idx = (day - 1) * stopsPerDay + slot;
      if (pool && idx < pool.length) {
        const tpl = pool[idx]!;
        stops.push({
          dayIndex: day,
          title: tpl.title,
          category: tpl.category,
          startTime: tpl.startTime,
          endTime: tpl.endTime,
          note: tpl.note,
          address: tpl.address,
          lat: tpl.lat,
          lng: tpl.lng,
          estimatedCostUsd: tpl.estimatedCostUsd,
          requiresAdvanceBooking: Boolean(tpl.requiresAdvanceBooking),
        });
      } else {
        const interest = interests[(day + slot) % interests.length]!;
        const slotTimes: Array<[string, string]> = [
          ['09:30', '11:30'],
          ['12:30', '14:30'],
          ['16:00', '18:30'],
        ];
        const [startTime, endTime] = slotTimes[slot % slotTimes.length]!;
        const cityShort = dest.split(',')[0]?.trim() || dest;
        stops.push({
          dayIndex: day,
          title: `${cityShort} ${interest} Highlight ${day}.${slot + 1}`,
          category: interest,
          startTime,
          endTime,
          note: `Curated ${interest.toLowerCase()} experience in ${cityShort} sized for ${state.groupSize ?? 1} traveller(s).`,
          address: dest,
          lat: state.destinationLat ?? 0,
          lng: state.destinationLng ?? 0,
          estimatedCostUsd: interest === 'Food' ? 22 : 18,
          requiresAdvanceBooking: slot === 0 && day === 1,
        });
      }
    }
  }

  const dateDescriptor =
    state.travelDateMode === 'SPECIFIC_DATES' && state.startDate && state.endDate
      ? `${days}-day itinerary (${state.startDate} to ${state.endDate})`
      : `${days}-day flexible itinerary${state.preferredTravelPeriod ? ` (${state.preferredTravelPeriod})` : ''}`;

  return {
    reply: `All your travel preferences are ready. Here is your personalized ${dateDescriptor} for ${dest} tailored for ${state.groupSize ?? 1} traveller(s) focused on ${interests.join(', ')}.`,
    suggestions: [
      'Adjust the daily pacing',
      'Swap one stop for a local cafe',
      'Change trip duration or budget',
    ],
    routeCard: {
      title: `${dest.split(',')[0]?.trim() || dest} ${days}-Day Personalized Plan`,
      highlights: [
        ...interests.slice(0, 2),
        state.travelDateMode === 'FLEXIBLE_DURATION' ? 'Flexible Dates' : `${days} Scheduled Days`,
      ],
      stops,
    },
  };
}
