defmodule PortfolioWeb.UserLive.Invite do
  use PortfolioWeb, :live_view

  alias Portfolio.Accounts

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm">
        <div class="text-center">
          <.header>
            Welcome {@user.email}
            <:subtitle>Confirm your account to finish signing up.</:subtitle>
          </.header>
        </div>

        <.form
          for={@form}
          id="invite_form"
          phx-mounted={JS.focus_first()}
          phx-submit="submit"
          action={~p"/login?_action=invited"}
          phx-trigger-action={@trigger_submit}
        >
          <input type="hidden" name={@form[:token].name} value={@form[:token].value} />
          <.button
            name={@form[:remember_me].name}
            value="true"
            phx-disable-with="Confirming..."
            class="w-full"
          >
            Confirm and stay logged in
          </.button>
          <.button phx-disable-with="Confirming..." variant="soft" class="w-full mt-2">
            Confirm and log in only this time
          </.button>
        </.form>
      </div>
    </Layouts.app>
    """
  end

  @impl Phoenix.LiveView
  def mount(%{"token" => token}, _session, socket) do
    if user = Accounts.get_user_by_invite_token(token) do
      form = to_form(%{"token" => token}, as: "user")

      {:ok, assign(socket, user: user, form: form, trigger_submit: false),
       temporary_assigns: [form: nil]}
    else
      {:ok,
       socket
       |> put_flash(:error, "Invite link is invalid or it has expired.")
       |> push_navigate(to: ~p"/login")}
    end
  end

  @impl Phoenix.LiveView
  def handle_event("submit", %{"user" => params}, socket) do
    {:noreply, assign(socket, form: to_form(params, as: "user"), trigger_submit: true)}
  end
end
