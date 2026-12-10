export interface SettlementExpenseInput {
  paidBy: string;
  baseAmountMinor: number;
  shares: Record<string, number>;
  visibility: 'group' | 'private';
}

export interface MemberNetBalance {
  uid: string;
  paidMinor: number;
  owedMinor: number;
  /** Positive means others owe this member; negative means this member owes others. */
  netMinor: number;
}

export interface SettlementTransfer {
  fromUid: string;
  toUid: string;
  amountMinor: number;
}

export interface SettlementSummary {
  totalGroupSpentMinor: number;
  balances: MemberNetBalance[];
  transfers: SettlementTransfer[];
}

/**
 * Pure integer minor-unit Minimum-Cash-Flow group bill settlement algorithm.
 * - Strictly excludes `visibility: 'private'` expenses.
 * - Zero floating-point drift (all math in integer cents/minor units).
 * - Produces at most (N - 1) simplified settlement transfers.
 */
export function computeMinimumCashFlow(
  expenses: SettlementExpenseInput[],
): SettlementSummary {
  const paidByUid = new Map<string, number>();
  const owedByUid = new Map<string, number>();
  const participants = new Set<string>();
  let totalGroupSpentMinor = 0;

  for (const exp of expenses) {
    if (exp.visibility !== 'group') continue;
    const amount = Math.max(0, Math.round(exp.baseAmountMinor));
    if (amount === 0) continue;

    totalGroupSpentMinor += amount;
    participants.add(exp.paidBy);
    paidByUid.set(exp.paidBy, (paidByUid.get(exp.paidBy) ?? 0) + amount);

    for (const [uid, rawShare] of Object.entries(exp.shares)) {
      const share = Math.max(0, Math.round(rawShare));
      participants.add(uid);
      owedByUid.set(uid, (owedByUid.get(uid) ?? 0) + share);
    }
  }

  const balances: MemberNetBalance[] = Array.from(participants)
    .sort()
    .map((uid) => {
      const paidMinor = paidByUid.get(uid) ?? 0;
      const owedMinor = owedByUid.get(uid) ?? 0;
      return {
        uid,
        paidMinor,
        owedMinor,
        netMinor: paidMinor - owedMinor,
      };
    });

  // Partition into debtors (net < 0) and creditors (net > 0)
  const debtors = balances
    .filter((b) => b.netMinor < 0)
    .map((b) => ({ uid: b.uid, remaining: -b.netMinor }));
  const creditors = balances
    .filter((b) => b.netMinor > 0)
    .map((b) => ({ uid: b.uid, remaining: b.netMinor }));

  const transfers: SettlementTransfer[] = [];

  while (debtors.length > 0 && creditors.length > 0) {
    // Always settle largest debtor against largest creditor for minimum transfer count
    debtors.sort((a, b) => b.remaining - a.remaining || a.uid.localeCompare(b.uid));
    creditors.sort((a, b) => b.remaining - a.remaining || a.uid.localeCompare(b.uid));

    const debtor = debtors[0]!;
    const creditor = creditors[0]!;
    const settleAmount = Math.min(debtor.remaining, creditor.remaining);

    if (settleAmount > 0) {
      transfers.push({
        fromUid: debtor.uid,
        toUid: creditor.uid,
        amountMinor: settleAmount,
      });
    }

    debtor.remaining -= settleAmount;
    creditor.remaining -= settleAmount;

    if (debtor.remaining <= 0) debtors.shift();
    if (creditor.remaining <= 0) creditors.shift();
  }

  return {
    totalGroupSpentMinor,
    balances,
    transfers,
  };
}

/**
 * Splits an integer minor-unit amount equally across participants, distributing any
 * indivisible remainder cents deterministically (1 cent each to the first R participants)
 * so `sum(shares) === amountMinor` always holds identically.
 */
export function computeEqualSplitShares(
  amountMinor: number,
  participantUids: string[],
): Record<string, number> {
  const unique = Array.from(new Set(participantUids));
  if (unique.length === 0) return {};
  const total = Math.max(0, Math.round(amountMinor));
  const baseShare = Math.floor(total / unique.length);
  const remainder = total % unique.length;

  const shares: Record<string, number> = {};
  unique.forEach((uid, idx) => {
    shares[uid] = baseShare + (idx < remainder ? 1 : 0);
  });
  return shares;
}
