import type { ChangeEvent } from 'react';

export type GameRulesValues = {
  min_team_members: number;
  max_team_members: number;
  min_teams: number;
  max_teams: number;
  require_device_binding: boolean;
  require_player_readiness: boolean;
  start_mode: 'MANUAL' | 'SCHEDULED' | 'ON_DEMAND';
};

export const defaultGameRules: GameRulesValues = {
  min_team_members: 1,
  max_team_members: 8,
  min_teams: 1,
  max_teams: 5,
  require_device_binding: true,
  require_player_readiness: true,
  start_mode: 'ON_DEMAND',
};

type NumberField = 'min_team_members' | 'max_team_members' | 'min_teams' | 'max_teams';
type BooleanField = 'require_device_binding' | 'require_player_readiness';

type Props = {
  values: GameRulesValues;
  errors?: Record<string, string | undefined>;
  onNumberChange: (field: NumberField, value: number) => void;
  onBooleanChange: (field: BooleanField, value: boolean) => void;
  onStartModeChange: (value: GameRulesValues['start_mode']) => void;
};

function numberField(
  field: NumberField,
  label: string,
  value: number,
  errors: Record<string, string | undefined>,
  onChange: Props['onNumberChange'],
) {
  const errorId = `${field}-error`;
  return (
    <label className="text-sm">
      {label}
      <input
        aria-label={label}
        aria-invalid={Boolean(errors[field])}
        aria-describedby={errors[field] ? errorId : undefined}
        className="nexo-input mt-2"
        type="number"
        min={1}
        max={32767}
        step={1}
        value={Number.isFinite(value) ? value : ''}
        onChange={(event: ChangeEvent<HTMLInputElement>) => onChange(field, event.target.valueAsNumber)}
      />
      {errors[field] && <span id={errorId} role="alert" className="mt-1 block text-xs text-[var(--nexo-danger)]">{errors[field]}</span>}
    </label>
  );
}

export function GameRulesFields({ values, errors = {}, onNumberChange, onBooleanChange, onStartModeChange }: Props) {
  return (
    <div className="space-y-5">
      <p className="text-sm leading-6 text-[var(--nexo-muted)]">
        حداقل یک عضو و یک تیم الزامی است. این قواعد برای نشست‌های جدید همین بازی اعمال می‌شود.
      </p>
      <div className="grid gap-4 sm:grid-cols-2">
        {numberField('min_team_members', 'حداقل اعضای هر تیم', values.min_team_members, errors, onNumberChange)}
        {numberField('max_team_members', 'حداکثر اعضای هر تیم', values.max_team_members, errors, onNumberChange)}
        {numberField('min_teams', 'حداقل تعداد تیم‌ها', values.min_teams, errors, onNumberChange)}
        {numberField('max_teams', 'حداکثر تعداد تیم‌ها', values.max_teams, errors, onNumberChange)}
      </div>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className="flex min-h-11 items-center gap-3 rounded-lg border border-[var(--nexo-border)] p-3 text-sm">
          <input
            aria-label="الزام اتصال دستگاه"
            type="checkbox"
            checked={values.require_device_binding}
            onChange={(event) => onBooleanChange('require_device_binding', event.target.checked)}
          />
          الزام اتصال دستگاه
        </label>
        <label className="flex min-h-11 items-center gap-3 rounded-lg border border-[var(--nexo-border)] p-3 text-sm">
          <input
            aria-label="الزام اعلام آمادگی"
            type="checkbox"
            checked={values.require_player_readiness}
            onChange={(event) => onBooleanChange('require_player_readiness', event.target.checked)}
          />
          الزام اعلام آمادگی بازیکن
        </label>
      </div>
      <label className="block text-sm">
        شیوه شروع بازی
        <select
          aria-label="شیوه شروع بازی"
          className="nexo-input mt-2"
          value={values.start_mode}
          onChange={(event) => onStartModeChange(event.target.value as GameRulesValues['start_mode'])}
        >
          <option value="MANUAL">شروع دستی توسط مدیر بازی</option>
          <option value="SCHEDULED">شروع زمان‌بندی‌شده</option>
          <option value="ON_DEMAND">شروع توسط کاپیتان، نشست مستقل تیم</option>
        </select>
      </label>
    </div>
  );
}
