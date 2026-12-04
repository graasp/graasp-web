# Route groups and their port order

This file lists every Route Group and the order they are ported in. Each group becomes a **Scenarios** issue and a **Port** issue, following the [porting recipe](porting-recipe.md). The routes come from [`docs/core-inventory/ROUTES.md`](../core-inventory/ROUTES.md), core `98fa66853`.

Decided in graasp-web#335.

## How the order works

- **Phases run in order.** Each phase has an **Opener**: a group that builds something the rest of the phase reuses. An Opener's Port issue blocks every other Port issue in its own phase and in the next phase.
- **Groups within a phase run in parallel** once the Opener is merged. Phase 2 has no Opener, so it starts as soon as phase 1's Opener is merged.
- **Scenarios issues are never ordered.** They only record Golden Files from core, so any of them can run at any time.
- **Telemetry**: once the proxy is live, the per-route span (ADR 0004) only reorders groups *within* a phase, busiest first. It never moves a group into another phase. A group's Port issue flags its routes that had zero calls over the last 30 days. Whether to port each of those routes or let it 404 when core shuts down is decided route by route, never automatically.

174 of core's 178 routes are ported. The other four are listed in [Not ported](#not-ported).

## Phase 1: no frontend contract

| Group | Routes | Notes |
|---|---|---|
| **search-rebuild** (Opener) | `GET /api/items/collections/search/rebuild`, plus the Monday 03:00 cron | Builds the Elixir search document builder, which every later group that writes to the index reuses (ADR 0009). Builds the header-secret plug. |
| meta | `GET /api/status`, `GET /api/version`, `GET /api/bust-cache`, `GET /api/maintenance/next` | Builds the admin shared-secret plug. `maintenance` is merged in. |

## Phase 2: leaves that return no packed items

| Group | Routes | Notes |
|---|---|---|
| tags | `GET /api/tags`, `GET /api/items/:itemId/tags`, `POST /api/items/:itemId/tags`, `DELETE /api/items/:itemId/tags/:tagId` | `tag` and `item/tag` merged. Writes reindex through the search document builder. |
| shortLink | `GET /api/items/short-links/:alias`, `GET /api/items/short-links/available/:alias`, `GET /api/items/short-links/list/:itemId`, `POST /api/items/short-links`, `DELETE /api/items/short-links/:alias`, `PATCH /api/items/short-links/:alias` | |
| itemFlag | `GET /api/items/flags`, `POST /api/items/:itemId/flags` | |
| member-profile | `GET /api/members/profile/own`, `GET /api/members/profile/:memberId`, `POST /api/members/profile`, `PATCH /api/members/profile` | |
| member-avatar | `POST /api/members/avatar`, `GET /api/members/:id/avatar/:size` | Storage. |
| geolocation | `GET /api/items/:id/geolocation`, `GET /api/items/geolocation`, `PUT /api/items/:id/geolocation`, `DELETE /api/items/:id/geolocation`, `GET /api/items/geolocation/reverse`, `GET /api/items/geolocation/search` | External geocoding calls behind Mox. |
| itemVisibility | `POST /api/items/:itemId/visibilities/:type`, `DELETE /api/items/:itemId/visibilities/:type` | |

## Phase 3: item reads, then leaves that return items

| Group | Routes | Notes |
|---|---|---|
| **item-reads** (Opener) | `GET /api/items/:id`, `GET /api/items/accessible`, `GET /api/items/:id/children`, `GET /api/items/:id/descendants`, `GET /api/items/:id/parents`, `GET /api/items/recycled` | Builds the PackedItem serializer (thumbnails, permission, hidden flag) that every later group returning items reuses. `item/recycled`'s read is merged in. |
| thumbnail | `POST /api/items/:id/thumbnails`, `GET /api/items/:id/thumbnails/:size`, `DELETE /api/items/:id/thumbnails` | |
| bookmarks | `GET /api/items/bookmarks`, `POST /api/items/bookmarks/:itemId`, `DELETE /api/items/bookmarks/:itemId` | |
| likes | `GET /api/items/liked`, `GET /api/items/:itemId/likes`, `POST /api/items/:itemId/like`, `DELETE /api/items/:itemId/like` | Writes update the search index. |
| publication | `POST /api/items/collections/search`, `POST /api/items/collections/facets`, `GET /api/items/collections/featured`, `GET /api/items/collections/liked`, `GET /api/items/collections/recent`, `GET /api/items/collections/members/:memberId`, `GET /api/items/collections/:itemId/informations`, `GET /api/items/publication/:itemId/status`, `GET /api/items/:itemId/validations/latest` | Search queries go to Meilisearch. Publishing is in phase 5, validation is in the Wave. |
| actions | `POST /api/items/:id/actions`, `GET /api/items/:id/actions/actions-by-day`, `GET /api/items/:id/actions/actions-by-hour`, `GET /api/items/:id/actions/actions-by-weekday`, `GET /api/members/actions`, `DELETE /api/members/members/:id/delete` | `member/action` merged in. The action export is in the Wave. |
| chat-reads | `GET /api/items/:itemId/chat`, `GET /api/items/mentions`, `PATCH /api/items/mentions/:mentionId`, `DELETE /api/items/mentions/:mentionId`, `DELETE /api/items/mentions` | `chat/mentions` plus chat's only non-publishing route. |
| memberships | `GET /api/items/:itemId/memberships`, `GET /api/items/:itemId/memberships/requests`, `GET /api/items/:itemId/memberships/requests/own`, `POST /api/items/:itemId/memberships/requests`, `DELETE /api/items/:itemId/memberships/requests/:memberId`, `POST /api/items/:itemId/enroll` | `MembershipRequest` and `enroll` merged in. Membership writes are in the Wave. |
| invitations | `GET /api/items/invitations/:id`, `GET /api/items/:id/invitations`, `PATCH /api/items/:id/invitations/:invitationId`, `DELETE /api/items/:id/invitations/:invitationId`, `POST /api/items/:id/invitations/:invitationId/send` | The three publishing invitation routes are in the Wave. |
| login-schema | `GET /api/items/:id/login-schema-type`, `GET /api/items/:id/login-schema`, `PUT /api/items/:id/login-schema`, `DELETE /api/items/:id/login-schema` | The guest login that issues a session is in phase 7. |
| member | `GET /api/members/current`, `GET /api/members/current/storage`, `GET /api/members/current/storage/files`, `GET /api/members/:id`, `PATCH /api/members/current`, `DELETE /api/members/current`, `POST /api/members/current/email/change`, `PATCH /api/members/current/email/change`, `POST /api/members/current/marketing/subscribe`, `POST /api/members/current/marketing/unsubscribe`, `GET /api/members/current/settings`, `POST /api/members/export-data` | `member/export-data` merged in. Builds the email-change token plug. |

## Phase 4: apps

| Group | Routes | Notes |
|---|---|---|
| **item-app** (Opener) | `GET /api/app-items/list`, `GET /api/app-items/most-used`, `POST /api/app-items/:itemId/api-access-token`, `GET /api/app-items/:itemId/context`, `POST /api/items/apps`, `PATCH /api/items/apps/:id` | Issues the App Token and builds the App Token plug (ADR 0005). The app item writes reuse the search document builder. CORS on `/api/app-items/*` also allows the origins of approved app publishers from the `publishers` table, as well as `CORS_ORIGIN_REGEX`; core reads the table once at boot (`app.controller.ts`). app-data and app-settings inherit this rule. |
| app-data | `POST /api/app-items/:itemId/app-data`, `PATCH /api/app-items/:itemId/app-data/:id`, `DELETE /api/app-items/:itemId/app-data/:id`, `GET /api/app-items/:itemId/app-data`, `POST /api/app-items/app-data/upload`, `GET /api/app-items/app-data/:id/download`, `POST /api/app-items/:itemId/app-action`, `GET /api/app-items/:itemId/app-action` | `appAction` merged in. Never publishes: app topics are dropped (ADR 0006). |
| app-settings | `POST /api/app-items/:itemId/app-settings`, `PATCH /api/app-items/:itemId/app-settings/:id`, `DELETE /api/app-items/:itemId/app-settings/:id`, `GET /api/app-items/:itemId/app-settings`, `POST /api/app-items/app-settings/upload`, `GET /api/app-items/app-settings/:id/download`, `POST /api/app-items/:itemId/chat-bot` | `appSetting/file` and `chatBot` merged in. OpenAI behind Mox. Never publishes. |

## Phase 5: item writes

| Group | Routes | Notes |
|---|---|---|
| **item-writes** (Opener) | `POST /api/items`, `PATCH /api/items/:id`, `PATCH /api/items/:id/reorder`, `POST /api/items/with-thumbnail` | Builds the shared item create and update actions (ordering, geolocation, creator membership, search reindex) that every item type reuses. |
| simple-types | `POST /api/items/folders`, `PATCH /api/items/folders/:id`, `POST /api/items/folders/:id/convert`, `POST /api/items/folders-with-thumbnail`, `POST /api/items/capsules`, `POST /api/items/capsules/:id/convert`, `POST /api/items/shortcuts`, `PATCH /api/items/shortcuts/:id`, `POST /api/items/documents`, `PATCH /api/items/documents/:id` | `folder`, `capsule`, `shortcut` and `document` merged. |
| publish | `POST /api/items/collections/:itemId/publish`, `DELETE /api/items/collections/:itemId/unpublish` | Email to contributors, search writes. |
| links-etherpad | `GET /api/items/embedded-links/metadata`, `POST /api/items/embedded-links`, `PATCH /api/items/embedded-links/:id`, `POST /api/items/etherpad/create`, `PATCH /api/items/etherpad/:id`, `GET /api/items/etherpad/view/:itemId` | Iframely and etherpad behind Mox. |
| file-h5p | `POST /api/items/upload`, `GET /api/items/:id/download`, `PATCH /api/items/files/:id`, `POST /api/items/h5p-import` | Storage-heavy. |
| import-export | `POST /api/items/zip-import`, `GET /api/items/:itemId/download-file`, `POST /api/items/:itemId/export`, `POST /api/items/:itemId/graasp-export` | Carries the export Job. BullMQ retires once this group and search-rebuild have moved (ADR 0009). |

## Phase 6: Websocket Wave

The Wave ships in one deploy (ADR 0006, ADR 0008), but it is too large for one agent session. So it is built as three **dark** Port issues, which merge controllers, Ash actions and publishers without adding any router lines, so production never reaches them. A fourth, **Flip**, issue adds all 18 router lines in one PR, and the ALB rule for `/api/ws` moves right after its deploy. The contract tests reach the dark routes through a router that exists only in the test environment. The three dark issues run in parallel. Flip is blocked by all three.

| Group | Routes |
|---|---|
| wave-chat (dark) | `POST /api/items/:itemId/chat`, `PATCH /api/items/:itemId/chat/:messageId`, `DELETE /api/items/:itemId/chat/:messageId`, `DELETE /api/items/:itemId/chat` |
| wave-memberships (dark) | `POST /api/items/:itemId/memberships`, `PATCH /api/items/:itemId/memberships/:id`, `DELETE /api/items/:itemId/memberships/:id`, `POST /api/items/:id/invite`, `POST /api/items/:id/invitations/upload-csv`, `POST /api/items/:id/invitations/upload-csv-template` |
| wave-item-operations (dark) | `DELETE /api/items`, `POST /api/items/move`, `POST /api/items/copy`, `POST /api/items/recycle`, `POST /api/items/restore`, `POST /api/items/:itemId/validate`, `POST /api/items/:id/actions/export` |
| **wave-flip** | `GET /api/ws`, plus the router lines for the 17 publishers above |

## Phase 7: auth and session issuance

| Group | Routes | Notes |
|---|---|---|
| **magicLink** (Opener) | `POST /api/register`, `POST /api/login`, `GET /api/auth`, `POST /api/logout` | Builds the magic-link token plug and the captcha plug. |
| password | `POST /api/login-password`, `POST /api/password`, `PATCH /api/password`, `POST /api/password/reset`, `PATCH /api/password/reset`, `GET /api/members/current/password/status` | Builds the password-reset token plug. |
| guest-login | `POST /api/items/:id/login` | Issues a guest session. |

## Not ported

- `GET /health`: outside `/api`. It is core's own ALB health check and goes away with core.
- `item/page` (`POST /api/items/pages`, `GET /api/items/pages/:id/ws`, `GET /api/items/pages/:id/ws/read`): pages are a beta feature that retires with core (ADR 0006). Creating a page keeps working on core until core shuts down.
