# Admin Invites Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace self-serve registration with admin-issued, tokenized invite links that activate and log in new users without any confirmation email.

**Architecture:** Admin enters an email, which pre-creates an unconfirmed `User` plus a long-lived, single-use `"invite"` `UserToken`, and returns a shareable URL. Visiting `/invite/:token` confirms the user and logs them in, reusing the existing magic-link session machinery. No registration/confirmation emails are sent; magic-link login and settings change-email emails are unchanged.

**Tech Stack:** Phoenix 1.8, LiveView, Ecto (SQLite), `phx.gen.auth` scaffolding.

**Spec:** Design agreed in conversation 2026-11-25 (see session). Key decisions: admin enters invitee email; invite token has its own context with 14-day validity, valid only while the user is unconfirmed; settings change-email email is kept as-is.

## Global Constraints

- Invite token context is `"invite"`, validity `@invite_validity_in_days 14`, hashed like other email tokens, `sent_to` = user email.
- An invite token is valid **only while the user is unconfirmed** (one-time activation); accepting it confirms the user and deletes all their tokens.
- No new outgoing emails. Do not touch magic-link login (`deliver_login_instructions`) behavior beyond removing the unconfirmed-copy branch, and do not touch the settings change-email email.
- Reuse `Portfolio.Accounts`, `UserToken`, `UserAuth.log_in_user`, and the session controller. Follow existing module/naming conventions (`Portfolio.*`, `PortfolioWeb.*`).

## Review Focus

- Expired invite token (older than 14 days) must be rejected at `/invite/:token` → flash error, redirect to `/login`. (Task 1 + Task 4 tests.)
- Already-confirmed user's invite token must not re-activate or log in via the invite path. (Task 1 `verify_invite_token_query` filters `is_nil(confirmed_at)`; Task 2 test.)
- Inviting an email that is already a confirmed user must not create a duplicate or leak; it returns an error the admin page shows. (Task 2 + Task 5 tests.)
- Garbage/undecodable token at `/invite/:token` must not crash. (Task 1 returns `:error`; Task 2 `get_user_by_invite_token` returns `nil`.)
- Non-admin visiting `/admin/invites` is redirected. (Task 5 test — covered by existing `:require_admin` on_mount.)

---

### Task 1: Invite token type

**Files:**
- Modify: `lib/website/accounts/user_token.ex`
- Test: `test/website/accounts_test.exs` (covered via Accounts in Task 2)

**Interfaces:**
- Produces: `UserToken.build_invite_token(user) :: {encoded_token :: String.t(), %UserToken{}}`; `UserToken.verify_invite_token_query(token) :: {:ok, Ecto.Query.t()} | :error` returning `{user, token}` rows only for unconfirmed users within validity.

- [ ] **Step 1: Add `@invite_validity_in_days 14` near the other validity module attrs.**

- [ ] **Step 2: Add `build_invite_token/1`** delegating to the existing `build_hashed_token(user, "invite", user.email)`.

- [ ] **Step 3: Add `verify_invite_token_query/1`** modeled on `verify_magic_link_token_query/1`: decode base64 (return `:error` on failure), hash, query `by_token_and_context_query(hashed, "invite")`, `join: user in assoc(token, :user)`, `where: token.inserted_at > ago(@invite_validity_in_days, "day")`, `where: is_nil(user.confirmed_at)`, `select: {user, token}`.

- [ ] **Step 4: Compile** — `mix compile --warnings-as-errors`. Expected: clean.

### Task 2: Accounts invite functions

**Files:**
- Modify: `lib/website/accounts.ex`
- Test: `test/website/accounts_test.exs`

**Interfaces:**
- Consumes: `UserToken.build_invite_token/1`, `UserToken.verify_invite_token_query/1` (Task 1); existing `register_user/1`, `update_user_and_delete_all_tokens/1`, `User.confirm_changeset/1`.
- Produces:
  - `Accounts.invite_user(email :: String.t()) :: {:ok, {%User{}, encoded_token :: String.t()}} | {:error, :already_confirmed} | {:error, %Ecto.Changeset{}}`
  - `Accounts.get_user_by_invite_token(token) :: %User{} | nil`
  - `Accounts.login_user_by_invite(token) :: {:ok, {%User{}, [%UserToken{}]}} | {:error, :not_found}`

- [ ] **Step 1: Write failing tests** in `accounts_test.exs`:

```elixir
describe "invite_user/1" do
  test "creates an unconfirmed user with an invite token and sends no email" do
    email = unique_user_email()
    {:ok, {user, token}} = Accounts.invite_user(email)
    assert user.email == email
    assert is_nil(user.confirmed_at)
    assert is_binary(token)
    {:ok, decoded} = Base.url_decode64(token, padding: false)
    ut = Repo.get_by(UserToken, token: :crypto.hash(:sha256, decoded))
    assert ut.context == "invite"
    assert ut.user_id == user.id
    assert_no_email_sent()
  end

  test "re-issues an invite for an existing unconfirmed user" do
    email = unique_user_email()
    {:ok, {user1, _}} = Accounts.invite_user(email)
    {:ok, {user2, token2}} = Accounts.invite_user(email)
    assert user1.id == user2.id
    assert is_binary(token2)
  end

  test "errors when the email is already a confirmed user" do
    user = user_fixture()
    assert {:error, :already_confirmed} = Accounts.invite_user(user.email)
  end

  test "returns a changeset error for an invalid email" do
    assert {:error, %Ecto.Changeset{}} = Accounts.invite_user("not valid")
  end
end

describe "login_user_by_invite/1" do
  test "confirms and logs in an unconfirmed invited user" do
    {:ok, {user, token}} = Accounts.invite_user(unique_user_email())
    {:ok, {logged_in, _expired}} = Accounts.login_user_by_invite(token)
    assert logged_in.id == user.id
    assert Accounts.get_user!(user.id).confirmed_at
  end

  test "rejects an expired invite token" do
    {:ok, {_user, token}} = Accounts.invite_user(unique_user_email())
    {:ok, decoded} = Base.url_decode64(token, padding: false)
    offset_user_token(:crypto.hash(:sha256, decoded), -15, :day)
    assert {:error, :not_found} = Accounts.login_user_by_invite(token)
  end

  test "rejects a token for an already confirmed user" do
    {:ok, {_user, token}} = Accounts.invite_user(unique_user_email())
    {:ok, _} = Accounts.login_user_by_invite(token)
    assert {:error, :not_found} = Accounts.login_user_by_invite(token)
  end

  test "rejects a garbage token" do
    assert {:error, :not_found} = Accounts.login_user_by_invite("oops")
  end
end
```

Note: `offset_user_token/3` in fixtures takes the hashed token bytes (matches `t.token`). Confirm the fixture matches on `t.token` (it does).

- [ ] **Step 2: Run** `mix test test/website/accounts_test.exs` — Expected: FAIL (functions undefined).

- [ ] **Step 3: Implement** `invite_user/1`, `get_user_by_invite_token/1`, `login_user_by_invite/1` in `accounts.ex` under a new `## Invites` section. `invite_user/1`: if `get_user_by_email(email)` is an unconfirmed `%User{}`, issue an invite for it; if a confirmed `%User{}`, return `{:error, :already_confirmed}`; if `nil`, `register_user(%{email: email})` then issue, propagating `{:error, changeset}`. Private `issue_invite/1` builds+inserts the invite token and returns `{user, encoded_token}`. `login_user_by_invite/1` mirrors the unconfirmed branch of `login_user_by_magic_link/1` using `verify_invite_token_query`.

- [ ] **Step 4: Run** `mix test test/website/accounts_test.exs` — Expected: PASS.

- [ ] **Step 5: Commit** (`feat: add admin invite account functions`).

### Task 3: Remove confirmation email and dead registration

**Files:**
- Modify: `lib/website/accounts/user_notifier.ex`
- Delete: `lib/website_web/live/user_live/registration.ex`

**Interfaces:**
- Produces: `deliver_login_instructions/2` always sends the magic-link copy.

- [ ] **Step 1: In `user_notifier.ex`,** replace `deliver_login_instructions/2`'s `case` with a direct call to the magic-link body; delete `deliver_confirmation_instructions/2`. Keep `deliver_magic_link_instructions/2` body inlined or retained. Keep the `User` alias (still used in the guard).

- [ ] **Step 2: Delete** `lib/website_web/live/user_live/registration.ex`.

- [ ] **Step 3: Run** `mix test test/website/accounts_test.exs test/website_web/live/user_live/confirmation_test.exs` — Expected: PASS (these assert token context/behavior, not email copy).

- [ ] **Step 4: Commit** (`refactor: drop confirmation email and dead registration view`).

### Task 4: Invite activation route, LiveView, and session controller

**Files:**
- Create: `lib/website_web/live/user_live/invite.ex`
- Modify: `lib/website_web/controllers/user_session_controller.ex`
- Modify: `lib/website_web/router.ex`
- Test: `test/website_web/live/user_live/invite_test.exs`

**Interfaces:**
- Consumes: `Accounts.get_user_by_invite_token/1`, `Accounts.login_user_by_invite/1` (Task 2); `UserAuth.log_in_user/3`, `UserAuth.disconnect_sessions/1`.
- Produces: route `live "/invite/:token", UserLive.Invite, :new` in the `:current_user` live_session; session controller `_action=invited` path.

- [ ] **Step 1: Write failing test** `invite_test.exs`:

```elixir
test "renders activation page for a valid invite", %{conn: conn} do
  {:ok, {_user, token}} = Accounts.invite_user(unique_user_email())
  {:ok, _lv, html} = live(conn, ~p"/invite/#{token}")
  assert html =~ "Welcome"
end

test "redirects for an invalid invite", %{conn: conn} do
  assert {:error, {:redirect, %{to: "/login"}}} = live(conn, ~p"/invite/invalid")
end

test "activates and logs in on submit", %{conn: conn} do
  {:ok, {user, token}} = Accounts.invite_user(unique_user_email())
  {:ok, lv, _html} = live(conn, ~p"/invite/#{token}")
  form = form(lv, "#invite_form", %{user: %{token: token}})
  conn = submit_form(form, conn)
  assert redirected_to(conn) == ~p"/users/settings"
  assert Accounts.get_user!(user.id).confirmed_at
end
```

- [ ] **Step 2: Run** `mix test test/website_web/live/user_live/invite_test.exs` — Expected: FAIL.

- [ ] **Step 3: Create `UserLive.Invite`** modeled on `UserLive.Confirmation`: `mount/3` loads the user via `get_user_by_invite_token/1`, redirects to `/login` with a flash on `nil`; renders `#invite_form` with a hidden `token` field and a confirm button, `action={~p"/login?_action=invited"}`, `phx-trigger-action={@trigger_submit}`; `handle_event("submit", ...)` sets `trigger_submit: true`.

- [ ] **Step 4: Add controller clause** in `user_session_controller.ex`: `create(conn, %{"_action" => "invited"} = params)` calling a private that runs `Accounts.login_user_by_invite(token)`, `UserAuth.disconnect_sessions/1`, and `UserAuth.log_in_user/3` on success; flash error + redirect to `/login` otherwise.

- [ ] **Step 5: Add route** `live "/invite/:token", UserLive.Invite, :new` inside the existing `live_session :current_user` block.

- [ ] **Step 6: Run** `mix test test/website_web/live/user_live/invite_test.exs` — Expected: PASS.

- [ ] **Step 7: Commit** (`feat: add invite activation flow`).

### Task 5: Admin invite page

**Files:**
- Create: `lib/website_web/live/admin_invite_live.ex`
- Modify: `lib/website_web/live/admin_live.ex`
- Modify: `lib/website_web/router.ex`
- Test: `test/website_web/live/admin_invite_live_test.exs`

**Interfaces:**
- Consumes: `Accounts.invite_user/1` (Task 2); `url(~p"/invite/#{token}")`.
- Produces: route `live "/invites", AdminInviteLive, :index` in the `:admin` live_session.

- [ ] **Step 1: Write failing test** `admin_invite_live_test.exs`:

```elixir
test "admin generates an invite link", %{conn: conn} do
  conn = log_in_user(conn, admin_user_fixture())
  {:ok, lv, _html} = live(conn, ~p"/admin/invites")
  email = unique_user_email()
  html = lv |> form("#invite_form", user: %{email: email}) |> render_submit()
  assert html =~ "/invite/"
end

test "shows an error for an already-registered email", %{conn: conn} do
  existing = user_fixture()
  conn = log_in_user(conn, admin_user_fixture())
  {:ok, lv, _html} = live(conn, ~p"/admin/invites")
  html = lv |> form("#invite_form", user: %{email: existing.email}) |> render_submit()
  assert html =~ "already"
end

test "redirects a non-admin", %{conn: conn} do
  conn = log_in_user(conn, user_fixture())
  assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/admin/invites")
end
```

- [ ] **Step 2: Run** `mix test test/website_web/live/admin_invite_live_test.exs` — Expected: FAIL.

- [ ] **Step 3: Create `AdminInviteLive`** (`:index`): form `#invite_form` with an email input bound to a `to_form` (changeset from `Accounts.change_user_email(%User{}, ...)`); `handle_event("generate", ...)` calls `Accounts.invite_user(email)`: on `{:ok, {user, token}}` assign the full `url(~p"/invite/#{token}")` to show in a readonly field; on `{:error, :already_confirmed}` add a form error ("has already been registered"); on `{:error, changeset}` re-render the form. Wrap in `<Layouts.app>`.

- [ ] **Step 4: Add route** `live "/invites", AdminInviteLive, :index` inside `live_session :admin`.

- [ ] **Step 5: Add a link** to `/admin/invites` in `AdminLive`'s list ("Invite a user").

- [ ] **Step 6: Run** `mix test test/website_web/live/admin_invite_live_test.exs` — Expected: PASS.

- [ ] **Step 7: Commit** (`feat: add admin invite page`).

### Task 6: Full verification

- [ ] **Step 1: Run** `mix precommit`. Expected: clean (compile warnings-as-errors, format, tests).
- [ ] **Step 2: Fix** any fallout, commit.
