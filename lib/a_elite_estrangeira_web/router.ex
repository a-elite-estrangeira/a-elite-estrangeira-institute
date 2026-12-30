defmodule AEliteEstrangeiraWeb.Router do
  @moduledoc false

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

  pipeline :account_pages do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {AEliteEstrangeiraWeb.Layouts, :root}
    plug :protect_from_forgery
  end

  pipeline :auth do
    plug :accepts, ["json"]
    plug :fetch_session
    plug :protect_from_forgery
  end

  pipeline :admin_api do
    plug :accepts, ["json"]
    plug AEliteEstrangeiraWeb.Plugs.AdminAuth
  end

  scope "/", AEliteEstrangeiraWeb do
    pipe_through :browser

    live "/", HomeLive
    live "/illuminati-dwb-monitoring", IlluminatiDwbMonitoringLive
    live "/illuminati-mission-control", IlluminatiMissionControlLive
    live "/illuminati-career-control", IlluminatiCareerControlLive
    live "/illuminati-career-control/files", IlluminatiCareerControlLive, :files
    live "/illuminati-bhv-telegram", IlluminatiBhvTelegramLive
    live "/illuminati-whatsapp-leads", IlluminatiWhatsAppLeadsLive
  end

  scope "/", AEliteEstrangeiraWeb do
    pipe_through :account_pages

    get "/login", AuthController, :login_page
    get "/signup", AuthController, :signup_page
  end

  scope "/auth", AEliteEstrangeiraWeb do
    pipe_through :auth

    get "/session", AuthController, :session
    post "/login", AuthController, :login
    post "/register", AuthController, :register
    post "/child", AuthController, :child
    post "/logout", AuthController, :logout
    post "/recover", AuthController, :recover
    post "/recovery-codes", AuthController, :recovery_code
  end

  scope "/api", AEliteEstrangeiraWeb do
    pipe_through :api
    post "/ask-ai", Api.AskAIController, :create
    get "/windows-agent", Api.WindowsAgentController, :show
    post "/windows-agent/prepare", Api.WindowsAgentController, :prepare
    post "/surface-events/run", Api.SurfaceEventController, :run
    get "/v1/session/state", Api.V1.SessionStateController, :show
    get "/v1/admin-roles", Api.V1.AdminRolesController, :index
    post "/v1/session-alerts", Api.V1.SessionAlertController, :create
    get "/v1/career-control", Api.V1.CareerControlController, :index
    post "/v1/career-control/actions", Api.V1.CareerControlController, :run_action
    get "/v1/whatsapp", Api.V1.WhatsAppController, :index
    post "/v1/whatsapp/preview", Api.V1.WhatsAppController, :preview
    post "/v1/whatsapp/actions", Api.V1.WhatsAppController, :run_action
    get "/v1/bhv-telegram", Api.V1.BhvTelegramController, :index
    post "/v1/bhv-telegram/actions", Api.V1.BhvTelegramController, :run_action
    get "/v1/mission-control", Api.V1.MissionControlController, :index
    post "/v1/mission-control/actions", Api.V1.MissionControlController, :run_action
    get "/v1/dwb-monitoring", Api.V1.DwbMonitoringController, :index
    post "/v1/dwb-monitoring/actions", Api.V1.DwbMonitoringController, :run_action
    get "/v1/database", Api.V1.DatabaseController, :index
    post "/v1/database/actions", Api.V1.DatabaseController, :run_action
    get "/v1/filesystem-watch", Api.V1.FilesystemWatchController, :index
    post "/v1/filesystem-watch/actions", Api.V1.FilesystemWatchController, :run_action
    get "/v1/skeleton", Api.V1.SkeletonController, :index
    post "/v1/skeleton/actions", Api.V1.SkeletonController, :run_action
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
    post "/member-grants", Api.V1.AccessControlController, :issue_member_grant
    post "/screen-locks", Api.V1.AccessControlController, :lock_screen
    post "/screen-unlocks", Api.V1.AccessControlController, :unlock_screen
    post "/session-pauses", Api.V1.AccessControlController, :pause_account
    post "/session-resumes", Api.V1.AccessControlController, :resume_account
    get "/security-kpi", Api.V1.AccessControlController, :security_kpi
  end
end
