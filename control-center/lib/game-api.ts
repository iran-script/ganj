import { api } from '@/lib/api-client';
import type { Game } from '@/types/api';

export type CreateGameInput = {
  organization_id: string;
  name: string;
  slug: string;
  description?: string;
  city?: string;
  default_timezone: string;
  status: 'DRAFT' | 'ACTIVE';
  pricing?: { mode: 'FREE' | 'PAID'; amount?: number; currency?: string };
  scenario_version_id?: string;
  min_team_members?: number;
  max_team_members?: number;
  min_teams?: number;
  max_teams?: number;
  require_device_binding?: boolean;
  require_player_readiness?: boolean;
  start_mode?: 'MANUAL' | 'SCHEDULED' | 'ON_DEMAND';
  reason: string;
};

export const gameApi = {
  create: (body: CreateGameInput) => api.post<Game>('/games', body, { headers: { 'Idempotency-Key': `control-game-${crypto.randomUUID()}` } }),
  update: (id: string, body: Partial<CreateGameInput>) => api.patch<Game>(`/games/${id}`, body),
  archive: (id: string, reason: string) => api.post<Game>(`/games/${id}/archive`, { reason }, { headers: { 'Idempotency-Key': `control-game-archive-${id}-${crypto.randomUUID()}` } }),
};
