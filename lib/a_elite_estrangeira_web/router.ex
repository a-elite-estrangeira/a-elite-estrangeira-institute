defmodule AEliteEstrangeiraWeb.Router do
  use AEliteEstrangeiraWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug AEliteEstrangeiraWeb.Plugs.AccessGuard, format: :html
    plug :fetch_live_flash
    plug :put_root_layout, html: {AEliteEstrangeiraWeb.Layouts, :root}
    plug :protect_from_forgery
  end

  pipeline :api do
    plug :accepts, ["json"]
    plug :fetch_session
    plug AEliteEstrangeiraWeb.Plugs.AccessGuard, format: :json
  end

  pipeline :admin_api do
    plug :accepts, ["json"]
    plug AEliteEstrangeiraWeb.Plugs.AdminAuth
  end

  scope "/", AEliteEstrangeiraWeb do
    pipe_through :browser

    live "/", PageController
    live "/illuminati-dwb-monitoring", IlluminatiDwbMonitoringLive
    live "/illuminati-mission-control", IlluminatiMissionControlLive
    live "/illuminati-career-control", IlluminatiCareerControlLive
    live "/illuminati-bhv-telegram", IlluminatiBhvTelegramLive
    get "/:page", SiteController, :page
  end

  scope "/api", AEliteEstrangeiraWeb do
    pipe_through :api
    get "/navigation", SiteController, :navigation
    get "/session", SiteController, :session
    post "/ask-ai", Api.AskAiController, :create
    get "/v1/session/state", Api.V1.SessionStateController, :show
    post "/v1/session-alerts", Api.V1.SessionAlertController, :create
  end

  scope "/api/v1/admin/access", AEliteEstrangeiraWeb do
    pipe_through :admin_api

    post "/ip-bans", Api.V1.AccessControlController, :ban_ip
    delete "/ip-bans", Api.V1.AccessControlController, :unban_ip
    post "/ip-unbans", Api.V1.AccessControlController, :unban_ip
    post "/account-bans", Api.V1.AccessControlController, :ban_account
    delete "/account-bans", Api.V1.AccessControlController, :unban_account
    post "/account-unbans", Api.V1.AccessControlController, :unban_account
    post "/session-revocations", Api.V1.AccessControlController, :revoke_session
    post "/account-session-revocations", Api.V1.AccessControlController, :revoke_account_sessions
  end
end
