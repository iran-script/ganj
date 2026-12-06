import { describe, expect, it } from 'vitest';
import { GAME_WIZARD_STEPS, SESSION_WIZARD_STEPS, hasPublishedScenarioVersion, isTeamEligible, pricingLabel } from '@/lib/wizard-utils';

describe('wizard frontend logic', () => {
  it('keeps the approved step order', () => {
    expect(GAME_WIZARD_STEPS).toHaveLength(5);
    expect(SESSION_WIZARD_STEPS[0]).toBe('انتخاب بازی');
    expect(GAME_WIZARD_STEPS.at(-1)).toBe('مرور و ثبت');
  });

  it('presents pricing and published-version states without backend assumptions', () => {
    expect(pricingLabel('FREE')).toBe('رایگان');
    expect(pricingLabel('PAID')).toBe('پولی');
    expect(hasPublishedScenarioVersion(['DRAFT', 'PUBLISHED'])).toBe(true);
    expect(hasPublishedScenarioVersion(['DRAFT'])).toBe(false);
  });

  it('uses the game configured member range, including solo games', () => {
    expect(isTeamEligible(1, 1, 1)).toBe(true);
    expect(isTeamEligible(4, 4, 8)).toBe(true);
    expect(isTeamEligible(9, 4, 8)).toBe(false);
  });
});
