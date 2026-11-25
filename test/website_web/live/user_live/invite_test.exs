defmodule PortfolioWeb.UserLive.InviteTest do
  use PortfolioWeb.ConnCase

  import Phoenix.LiveViewTest
  import Portfolio.AccountsFixtures

  alias Portfolio.Accounts

  describe "Accept invite" do
    test "renders activation page for a valid invite", %{conn: conn} do
      {:ok, {_user, token}} = Accounts.invite_user(unique_user_email())
      {:ok, _lv, html} = live(conn, ~p"/invite/#{token}")
      assert html =~ "Welcome"
    end

    test "redirects for an invalid invite", %{conn: conn} do
      {:ok, _lv, html} =
        live(conn, ~p"/invite/invalid")
        |> follow_redirect(conn, ~p"/login")

      assert html =~ "invalid or it has expired"
    end

    test "activates and logs in on submit", %{conn: conn} do
      {:ok, {user, token}} = Accounts.invite_user(unique_user_email())
      {:ok, lv, _html} = live(conn, ~p"/invite/#{token}")

      form = form(lv, "#invite_form", %{"user" => %{"token" => token}})
      render_submit(form)
      conn = follow_trigger_action(form, conn)

      assert Accounts.get_user!(user.id).confirmed_at
      assert get_session(conn, :user_token)
      assert redirected_to(conn) == ~p"/"
    end
  end
end
