defmodule PortfolioWeb.AdminInviteLive do
  use PortfolioWeb, :live_view

  alias Portfolio.Accounts
  alias Portfolio.Accounts.User

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-lg">
        <.header>
          Invite a user
          <:subtitle>Generate a link to share manually. Anyone with the link can sign up.</:subtitle>
        </.header>

        <.form for={@form} id="invite_form" phx-submit="generate" phx-change="validate" class="mt-6">
          <.input
            field={@form[:email]}
            type="email"
            label="Email"
            autocomplete="off"
            spellcheck="false"
            required
            phx-mounted={JS.focus()}
          />
          <.button phx-disable-with="Generating..." class="w-full">Generate invite link</.button>
        </.form>

        <div :if={@invite_url} class="mt-6 rounded-md border border-zinc-200 bg-zinc-50 p-4">
          <p class="text-sm font-medium text-zinc-700">Invite link for {@invite_email}</p>
          <input
            type="text"
            readonly
            value={@invite_url}
            id="invite_url"
            class="mt-2 w-full rounded-md border border-zinc-300 bg-white px-3 py-2 text-sm"
            onfocus="this.select()"
          />
        </div>
      </div>
    </Layouts.app>
    """
  end

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(invite_url: nil, invite_email: nil)
     |> assign_form(change_email(""))}
  end

  @impl Phoenix.LiveView
  def handle_event("validate", %{"user" => %{"email" => email}}, socket) do
    {:noreply, assign_form(socket, Map.put(change_email(email), :action, :validate))}
  end

  def handle_event("generate", %{"user" => %{"email" => email}}, socket) do
    case Accounts.invite_user(email) do
      {:ok, {user, token}} ->
        {:noreply,
         socket
         |> assign(invite_url: url(~p"/invite/#{token}"), invite_email: user.email)
         |> assign_form(change_email(""))}

      {:error, :already_confirmed} ->
        changeset =
          email
          |> change_email()
          |> Ecto.Changeset.add_error(:email, "has already been registered")
          |> Map.put(:action, :validate)

        {:noreply, assign_form(socket, changeset)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_form(socket, Map.put(changeset, :action, :validate))}
    end
  end

  defp change_email(email) do
    Accounts.change_user_email(%User{}, %{"email" => email}, validate_unique: false)
  end

  defp assign_form(socket, changeset) do
    assign(socket, form: to_form(changeset, as: "user"))
  end
end
