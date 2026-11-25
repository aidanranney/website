defmodule PortfolioWeb.Router do
  use PortfolioWeb, :router

  import PortfolioWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {PortfolioWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", PortfolioWeb do
    pipe_through :browser

    get "/", PageController, :home
    get "/about", PageController, :about
    get "/contact", PageController, :contact
  end

  scope "/admin", PortfolioWeb do
    pipe_through :browser

    live_session :admin, on_mount: [{PortfolioWeb.UserAuth, :require_admin}] do
      live "/", AdminLive, :index
      live "/invites", AdminInviteLive, :index
      live "/movie-nights", AdminMovieNightLive, :index
      live "/movie-nights/new", AdminMovieNightLive, :new
      live "/movie-nights/:id/edit", AdminMovieNightLive, :edit
    end
  end

  # Other scopes may use custom stacks.
  # scope "/api", PortfolioWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard in development
  if Application.compile_env(:website, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: PortfolioWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  ## Authentication routes

  scope "/", PortfolioWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{PortfolioWeb.UserAuth, :require_authenticated}] do
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
      live "/movie-night", MovieNightLive.Index, :index
      live "/movie-night/:id", MovieNightLive.Show, :show
    end

    post "/users/update-password", UserSessionController, :update_password
  end

  scope "/", PortfolioWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{PortfolioWeb.UserAuth, :mount_current_scope}] do
      live "/login", UserLive.Login, :new
      live "/login/:token", UserLive.Confirmation, :new
      live "/invite/:token", UserLive.Invite, :new
    end

    post "/login", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
  end
end
