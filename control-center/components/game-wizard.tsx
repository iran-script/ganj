'use client';

import { useState } from 'react';
import { useRouter } from 'next/navigation';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { z } from 'zod';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import { gameApi } from '@/lib/game-api';
import { normalizeApiError } from '@/lib/api-error';
import { queries } from '@/lib/queries';
import { Button, ErrorState, LoadingState, PageHeader } from '@/components/ui';
import { FormSection, InlineNotice, ReviewRow, Stepper, ValidationSummary, WizardFooter } from '@/components/wizard';
import { defaultGameRules, GameRulesFields } from '@/components/game-rules-fields';

const schema = z.object({
  name: z.string().min(2, 'نام بازی الزامی است.').max(255),
  slug: z.string().regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/, 'شناسه باید با حروف انگلیسی و خط تیره باشد.'),
  description: z.string().max(10000).optional(),
  default_timezone: z.string().min(1, 'منطقه زمانی الزامی است.'),
  status: z.enum(['DRAFT', 'ACTIVE']),
  pricing_mode: z.enum(['FREE', 'PAID']),
  amount: z.coerce.number().min(0).optional(),
  currency: z.string().max(10).optional(),
  scenario_id: z.string().uuid().optional().or(z.literal('')),
  scenario_version_id: z.string().uuid().optional().or(z.literal('')),
  min_team_members: z.coerce.number().int().min(1).max(32767),
  max_team_members: z.coerce.number().int().min(1).max(32767),
  min_teams: z.coerce.number().int().min(1).max(32767),
  max_teams: z.coerce.number().int().min(1).max(32767),
  require_device_binding: z.boolean(),
  require_player_readiness: z.boolean(),
  start_mode: z.enum(['MANUAL', 'SCHEDULED']),
}).superRefine((values, context) => {
  if (values.min_team_members > values.max_team_members) context.addIssue({ code: 'custom', path: ['max_team_members'], message: 'حداکثر اعضا باید با حداقل اعضا برابر یا بیشتر باشد.' });
  if (values.min_teams > values.max_teams) context.addIssue({ code: 'custom', path: ['max_teams'], message: 'حداکثر تیم‌ها باید با حداقل تیم‌ها برابر یا بیشتر باشد.' });
});
type GameForm = z.infer<typeof schema>;

export function GameWizard() {
  const router = useRouter();
  const cache = useQueryClient();
  const [step, setStep] = useState(0);
  const [serverError, setServerError] = useState('');
  const gamesContext = useQuery(queries.organizations());
  const scenarios = useQuery(queries.scenarios());
  const form = useForm<GameForm>({ resolver: zodResolver(schema), defaultValues: { ...defaultGameRules, default_timezone: 'Asia/Tehran', status: 'DRAFT', pricing_mode: 'FREE', currency: 'IRR' } });
  const selectedScenario = form.watch('scenario_id');
  const selectedVersion = form.watch('scenario_version_id');
  const scenarioVersions = useQuery({ ...queries.scenarioVersions(selectedScenario ?? ''), enabled: Boolean(selectedScenario) });
  const mutation = useMutation({ mutationFn: (values: GameForm) => { const organization = gamesContext.data?.[0]; if (!organization) throw new Error('سازمان فعالی برای ثبت بازی پیدا نشد.'); return gameApi.create({ organization_id: organization.id, name: values.name, slug: values.slug, description: values.description, default_timezone: values.default_timezone, status: values.status, pricing: values.pricing_mode === 'FREE' ? { mode: 'FREE', amount: 0, currency: values.currency || 'IRR' } : { mode: 'PAID', amount: values.amount, currency: values.currency }, scenario_version_id: values.scenario_version_id || undefined, min_team_members: values.min_team_members, max_team_members: values.max_team_members, min_teams: values.min_teams, max_teams: values.max_teams, require_device_binding: values.require_device_binding, require_player_readiness: values.require_player_readiness, start_mode: values.start_mode, reason: 'Create game and configure rules from Control Center' }); }, onSuccess: (game) => { void cache.invalidateQueries({ queryKey: ['games'] }); router.replace(`/control/games/${game.id}`); }, onError: (error) => setServerError(normalizeApiError(error).message) });
  if (gamesContext.isPending || scenarios.isPending) return <LoadingState label="در حال آماده‌سازی فرم بازی..." />;
  if (gamesContext.isError || scenarios.isError) return <ErrorState message="اطلاعات پایه فرم بازی در دسترس نیست." onRetry={() => { void gamesContext.refetch(); void scenarios.refetch(); }} />;
  const values = form.getValues();
  const next = async () => { const fields: Array<keyof GameForm> = step === 0 ? ['name', 'slug', 'default_timezone'] : step === 2 ? ['pricing_mode', ...(values.pricing_mode === 'PAID' ? ['amount', 'currency'] as const : [])] : []; if (await form.trigger(step === 3 ? undefined : fields)) setStep((current) => Math.min(4, current + 1)); };
  return <><PageHeader eyebrow="GAME CREATION / WIZARD" title="ایجاد بازی" description="بازی را مرحله‌به‌مرحله پیکربندی کنید؛ ثبت نهایی فقط پس از پاسخ موفق API انجام می‌شود." actions={<Button variant="secondary" href="/control/games">انصراف</Button>} /><Stepper steps={['اطلاعات پایه', 'سناریو', 'قیمت‌گذاری', 'تنظیمات بازی', 'مرور و ثبت']} current={step} /><ValidationSummary message={serverError} />{step === 0 && <FormSection title="اطلاعات پایه" description="نام و مشخصات قابل نمایش بازی."><div className="grid gap-4 md:grid-cols-2"><label className="text-sm">نام بازی<input {...form.register('name')} className="nexo-input mt-2" />{form.formState.errors.name && <span className="mt-1 block text-xs text-[var(--nexo-danger)]">{form.formState.errors.name.message}</span>}</label><label className="text-sm">شناسه فنی<input {...form.register('slug')} dir="ltr" className="nexo-input mt-2 text-left" placeholder="urban-quest" />{form.formState.errors.slug && <span className="mt-1 block text-xs text-[var(--nexo-danger)]">{form.formState.errors.slug.message}</span>}</label><label className="text-sm md:col-span-2">توضیح<input {...form.register('description')} className="nexo-input mt-2" /></label><label className="text-sm">منطقه زمانی<input {...form.register('default_timezone')} dir="ltr" className="nexo-input mt-2 text-left" /></label><label className="text-sm">وضعیت پس از ثبت<select {...form.register('status')} className="nexo-input mt-2"><option value="DRAFT">پیش‌نویس</option><option value="ACTIVE">فعال</option></select></label></div></FormSection>}{step === 1 && <FormSection title="سناریو" description="فقط نسخه منتشرشده برای بازی production-ready قابل انتخاب است."><label className="block text-sm">سناریو<select className="nexo-input mt-2" value={selectedScenario ?? ''} onChange={(event) => { form.setValue('scenario_id', event.target.value); form.setValue('scenario_version_id', ''); }}><option value="">بدون سناریو</option>{scenarios.data.map((scenario) => <option key={scenario.id} value={scenario.id}>{scenario.title}</option>)}</select></label>{selectedScenario && <label className="mt-4 block text-sm">نسخه منتشرشده<select {...form.register('scenario_version_id')} className="nexo-input mt-2"><option value="">انتخاب نسخه</option>{scenarioVersions.data?.filter((version) => version.status === 'PUBLISHED').map((version) => <option key={version.id} value={version.id}>نسخه {version.version_no} · منتشرشده</option>)}</select></label>}{(!selectedScenario || (selectedScenario && !scenarioVersions.data?.some((version) => version.status === 'PUBLISHED'))) && <InlineNotice tone="warning">برای این بازی هنوز نسخه سناریوی منتشرشده‌ای انتخاب نشده است.</InlineNotice>}</FormSection>}{step === 2 && <FormSection title="قیمت‌گذاری" description="پرداخت آنلاین در این slice پیاده‌سازی نشده است."><div className="grid gap-3 sm:grid-cols-2"><label className={`cursor-pointer rounded-xl border p-4 ${form.watch('pricing_mode') === 'FREE' ? 'border-[var(--nexo-amber)] bg-[var(--nexo-selected)]' : 'border-[var(--nexo-border)]'}`}><input type="radio" value="FREE" {...form.register('pricing_mode')} /> <span className="mr-2 font-semibold">رایگان</span><p className="mt-2 text-xs text-[var(--nexo-muted)]">بدون هزینه؛ مبلغ صفر در مدل بازی ثبت می‌شود.</p></label><label className={`cursor-pointer rounded-xl border p-4 ${form.watch('pricing_mode') === 'PAID' ? 'border-[var(--nexo-amber)] bg-[var(--nexo-selected)]' : 'border-[var(--nexo-border)]'}`}><input type="radio" value="PAID" {...form.register('pricing_mode')} /> <span className="mr-2 font-semibold">پولی</span><p className="mt-2 text-xs text-[var(--nexo-muted)]">قیمت ثبت می‌شود؛ اتصال پرداخت در دسترس نیست.</p></label></div>{form.watch('pricing_mode') === 'PAID' && <div className="mt-4 grid gap-4 sm:grid-cols-2"><label className="text-sm">مبلغ<input type="number" {...form.register('amount')} className="nexo-input mt-2" /></label><label className="text-sm">واحد پول<input {...form.register('currency')} dir="ltr" className="nexo-input mt-2 text-left" /></label></div>}<InlineNotice tone="info">این فرم فقط قرارداد قیمت‌گذاری بازی را ثبت می‌کند و پرداخت واقعی انجام نمی‌دهد.</InlineNotice></FormSection>}{step === 3 && <FormSection title="تنظیمات بازی" description="تعداد تیم‌ها، اندازه تیم و مراحل ورود را برای همین بازی تعیین کنید."><GameRulesFields values={{ min_team_members: form.watch('min_team_members'), max_team_members: form.watch('max_team_members'), min_teams: form.watch('min_teams'), max_teams: form.watch('max_teams'), require_device_binding: form.watch('require_device_binding'), require_player_readiness: form.watch('require_player_readiness'), start_mode: form.watch('start_mode') }} errors={{ min_team_members: form.formState.errors.min_team_members?.message, max_team_members: form.formState.errors.max_team_members?.message, min_teams: form.formState.errors.min_teams?.message, max_teams: form.formState.errors.max_teams?.message }} onNumberChange={(field, value) => form.setValue(field, value, { shouldValidate: true })} onBooleanChange={(field, value) => form.setValue(field, value)} onStartModeChange={(value) => form.setValue('start_mode', value)} /></FormSection>}{step === 4 && <FormSection title="مرور و ثبت" description="پیش از ثبت نهایی اطلاعات را کنترل کنید."><dl>{[['نام بازی', values.name || '—'], ['شناسه', values.slug || '—'], ['وضعیت', values.status === 'ACTIVE' ? 'فعال' : 'پیش‌نویس'], ['قیمت‌گذاری', values.pricing_mode === 'PAID' ? `پولی · ${values.amount ?? '—'} ${values.currency ?? ''}` : 'رایگان'], ['سناریو', selectedScenario ? scenarioVersions.data?.find((version) => version.id === selectedVersion)?.version_no ? `نسخه ${scenarioVersions.data.find((version) => version.id === selectedVersion)?.version_no}` : 'انتخاب‌شده' : 'تخصیص نشده'], ['اعضای هر تیم', `${values.min_team_members} تا ${values.max_team_members}`], ['تعداد تیم‌ها', `${values.min_teams} تا ${values.max_teams}`], ['اتصال دستگاه', values.require_device_binding ? 'الزامی' : 'اختیاری'], ['اعلام آمادگی', values.require_player_readiness ? 'الزامی' : 'اختیاری'], ['شروع', values.start_mode === 'SCHEDULED' ? 'زمان‌بندی‌شده' : 'دستی']].map(([label, value]) => <ReviewRow key={String(label)} label={String(label)} value={String(value)} />)}</dl>{values.pricing_mode === 'PAID' && <InlineNotice tone="warning">پرداخت آنلاین در backend/Control Center فعال نشده است.</InlineNotice>}</FormSection>}<WizardFooter current={step} total={5} onBack={() => setStep((current) => Math.max(0, current - 1))} onNext={() => void next()} onSubmit={() => { setServerError(''); void form.handleSubmit((values) => mutation.mutate(values))(); }} submitting={mutation.isPending} /></>;
}
