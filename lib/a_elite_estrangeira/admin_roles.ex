defmodule AEliteEstrangeira.AdminRoles do
  @moduledoc false

  @roles [
    %{
      id: "owner_admin",
      label: "Owner Admin",
      mandate: "The installer of this institute. Approves the irreversible and grants roles.",
      capabilities: [
        "approve_irreversible",
        "grant_roles",
        "view_admin_panel",
        "view_client_panel",
        "view_exterior_panel",
        "view_audit",
        "issue_recovery_code"
      ]
    },
    %{
      id: "operator",
      label: "Operator",
      mandate: "Executes approved missions on the surfaces. Never approves its own work.",
      capabilities: [
        "execute_approved",
        "view_admin_panel",
        "view_client_panel",
        "view_exterior_panel"
      ]
    },
    %{
      id: "analyst",
      label: "Analyst",
      mandate: "Reads and judges inside its mandate, and recommends. Never executes.",
      capabilities: [
        "read_mandate",
        "recommend",
        "view_admin_panel",
        "view_client_panel",
        "view_exterior_panel"
      ]
    },
    %{
      id: "auditor",
      label: "Auditor",
      mandate: "Read-only over logs, counts and hashes. Never executes, never approves.",
      capabilities: [
        "view_audit",
        "view_admin_panel",
        "view_client_panel",
        "view_exterior_panel"
      ]
    },
    %{
      id: "client",
      label: "Client",
      mandate:
        "Holds an account in this installation and uses the client surfaces inside the declared access rules.",
      capabilities: ["view_client_panel", "view_exterior_panel"]
    },
    %{
      id: "exterior",
      label: "Exterior",
      mandate: "Outside the installation. Sees the public institute, no protected data.",
      capabilities: ["view_exterior_panel"]
    }
  ]

  @surfaces [
    %{
      id: "mission_control",
      title: "Illuminati Mission Control",
      description: "Objectives, saved events and watchdog recovery.",
      href: "/illuminati-mission-control",
      status: "live"
    },
    %{
      id: "dwb_monitoring",
      title: "Illuminati DwB Monitoring",
      description: "Scan, detection, report and export through the dissemination gate.",
      href: "/illuminati-dwb-monitoring",
      status: "live"
    },
    %{
      id: "career_control",
      title: "Illuminati Career Control",
      description: "Signed-in profile, resumes, job search and applications.",
      href: "/illuminati-career-control",
      status: "live"
    },
    %{
      id: "bhv_telegram",
      title: "Illuminati BhV Telegram",
      description: "Behavioral surface over the messaging channel.",
      href: "/illuminati-bhv-telegram",
      status: "live"
    },
    %{
      id: "whatsapp_leads",
      title: "Illuminati WhatsApp Leads",
      description: "Simulated messaging leads. No real account, number or sending.",
      href: "/illuminati-whatsapp-leads",
      status: "simulated"
    }
  ]

  def roles, do: @roles

  def role_ids, do: Enum.map(@roles, & &1.id)

  def allowed?(role_id, capability) do
    case Enum.find(@roles, &(&1.id == role_id)) do
      nil -> false
      role -> capability in role.capabilities
    end
  end

  def deterministic_role(remote_ip, account \\ nil) do
    cond do
      loopback?(remote_ip) -> "owner_admin"
      is_map(account) -> "client"
      true -> "exterior"
    end
  end

  def payload(remote_ip, opts \\ []) do
    account = Keyword.get(opts, :account)
    current_role = deterministic_role(remote_ip, account)
    can_view_admin_panel = allowed?(current_role, "view_admin_panel")

    %{
      current_role: current_role,
      deterministic: true,
      basis: basis(current_role),
      authenticated: is_map(account),
      account: account,
      can_view_admin_panel: can_view_admin_panel,
      can_view_client_panel: true,
      can_view_exterior_panel: true,
      roles: if(can_view_admin_panel, do: @roles, else: []),
      panels: %{
        admin: if(can_view_admin_panel, do: admin_panel(), else: nil),
        exterior: exterior_panel(),
        client: client_panel(account)
      }
    }
  end

  defp basis("owner_admin"), do: "installer_local"
  defp basis("client"), do: "account_session"
  defp basis(_role), do: "outside_installation"

  defp admin_panel do
    %{
      title: "Admin",
      note: "Deterministic: the installer of this institute is its Owner Admin.",
      sections: [
        %{
          id: "surfaces",
          title: "Live surfaces",
          items: @surfaces
        },
        %{
          id: "administration",
          title: "Administration",
          items: [
            %{
              id: "access_control",
              title: "Access control and security KPI",
              description:
                "Lock, pause, revoke, ban and counted copy or export denials. The KPI endpoint stays fail-closed without the admin token.",
              href: "/api/v1/admin/access/security-kpi",
              status: "admin token"
            },
            %{
              id: "database",
              title: "Local database",
              description:
                "Database state, schema guarantee and the stations already connected to it.",
              href: "/api/v1/database",
              status: "backend"
            },
            %{
              id: "filesystem_watch",
              title: "Filesystem watch",
              description: "Skeleton files watched by content hash, with changes declared.",
              href: "/api/v1/filesystem-watch",
              status: "backend"
            },
            %{
              id: "skeleton",
              title: "Skeleton",
              description: "Memory, hooks, goals, channels, agents and declared surfaces.",
              href: "/api/v1/skeleton",
              status: "backend"
            },
            %{
              id: "recovery_code",
              title: "Account recovery code",
              description:
                "Issue one recovery code for a local account. The code is shown once and expires.",
              action: "recovery_code",
              status: "owner only"
            }
          ]
        }
      ]
    }
  end

  defp exterior_panel do
    %{
      title: "Exterior",
      note: "Outside the installation: public institute content only, no protected data.",
      sections: [
        %{
          id: "institute",
          title: "A Elite Estrangeira",
          items: [
            %{
              id: "home",
              title: "A Elite Estrangeira",
              description:
                "Bringing the true light of knowledge to those capable of questioning enough to seek it.",
              href: "/",
              status: "public"
            },
            %{
              id: "courses",
              title: "Courses",
              description:
                "Intelligence Cycle — planning and direction, collection, processing, analysis and production, and dissemination.",
              href: "/",
              status: "public"
            },
            %{
              id: "sign_in",
              title: "Sign in",
              description: "Use your A Elite Estrangeira account.",
              href: "/login",
              status: "account"
            },
            %{
              id: "sign_up",
              title: "Sign up",
              description: "Create a personal, child-supervised or company account.",
              href: "/signup",
              status: "account"
            }
          ]
        },
        %{
          id: "boundary",
          title: "Boundary",
          items: [
            %{
              id: "protected_data",
              title: "Protected data stays inside",
              description:
                "Client surfaces, administration and audit content are not sent to the exterior panel.",
              status: "declared"
            },
            %{
              id: "client_account",
              title: "Client account",
              description: "The Client panel is the entrance for account holders.",
              action: "client",
              status: "declared"
            }
          ]
        }
      ]
    }
  end

  defp client_panel(account) do
    account_items =
      if is_map(account) do
        [
          %{
            id: "active_session",
            title: "Active session",
            description: account_description(account),
            status: "signed in"
          },
          %{
            id: "sign_out",
            title: "Sign out",
            description: "End this local account session.",
            action: "sign_out",
            status: "account"
          }
        ]
      else
        [
          %{
            id: "sign_in",
            title: "Sign in",
            description: "Use your A Elite Estrangeira account.",
            href: "/login",
            status: "account"
          },
          %{
            id: "sign_up",
            title: "Sign up",
            description: "Create a personal, child-supervised or company account.",
            href: "/signup",
            status: "account"
          }
        ]
      end

    %{
      title: "Client",
      note: "Client entrance: account first, then the surfaces inside the declared access rules.",
      sections: [
        %{
          id: "account",
          title: "Account",
          items: account_items
        },
        %{
          id: "surfaces",
          title: "Client surfaces",
          items: @surfaces
        },
        %{
          id: "access",
          title: "Access rules",
          items: [
            %{
              id: "grant",
              title: "Seven-minute access grants",
              description: "Access grants expire automatically and reopen only by a new request.",
              status: "declared"
            },
            %{
              id: "lock_pause",
              title: "Lock and pause",
              description:
                "Administration can lock or pause the client screen in real time. Locked or paused access returns no protected data.",
              status: "declared"
            },
            %{
              id: "copy_export",
              title: "Copy and export",
              description:
                "Copy or export attempts during lock or pause are denied and counted. DwB export leaves only through the dissemination gate.",
              status: "declared"
            },
            %{
              id: "next_pages",
              title: "Next client pages",
              description:
                "Login and sign up are attached now. The other client pages attach to this panel as they are declared.",
              status: "declared place"
            }
          ]
        }
      ]
    }
  end

  defp account_description(account) do
    label =
      Map.get(account, :company) || Map.get(account, "company") || Map.get(account, :email) ||
        Map.get(account, "email") || "Local account"

    type = Map.get(account, :type) || Map.get(account, "type") || "personal"
    "#{label} · #{type}"
  end

  defp loopback?({127, _b, _c, _d}), do: true
  defp loopback?({0, 0, 0, 0, 0, 0, 0, 1}), do: true
  defp loopback?({0, 0, 0, 0, 0, 0xFFFF, 0x7F00, _low}), do: true
  defp loopback?(_other), do: false
end
