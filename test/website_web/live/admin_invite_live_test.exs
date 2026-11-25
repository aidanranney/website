defmodule PortfolioWeb.AdminInviteLiveTest do
  use PortfolioWeb.ConnCase

  import Phoenix.LiveViewTest
  import Portfolio.AccountsFixtures

  test "redirects a non-admin", %{conn: conn} do
    conn = log_in_user(conn, user_fixture())
    assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/admin/invites")
  end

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
end
