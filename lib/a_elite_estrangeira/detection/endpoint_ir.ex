defmodule AEliteEstrangeira.Detection.Lolbin do
  @expected %{"wsmprovhost.exe" => ["svchost.exe"], "powershell.exe" => ["explorer.exe", "cmd.exe"]}
  @watch ~w(cmd.exe rar.exe at.exe schtasks.exe psexec.exe wmic.exe net.exe reg.exe sc.exe mofcomp.exe scrcons.exe vssadmin.exe bcdedit.exe wbadmin.exe ntdsutil.exe procdump.exe rundll32.exe winrs.exe)

  def check(parent, child) do
    cond do
      child in ["mofcomp.exe", "scrcons.exe"] -> {:flag, :wmi_persistence}
      Map.has_key?(@expected, child) and parent not in @expected[child] -> {:flag, :wrong_parent}
      child in @watch -> {:watch, :legitimate_tool}
      true -> :ok
    end
  end
end

defmodule AEliteEstrangeira.Detection.Injection do
  @targets ~w(lsass.exe csrss.exe winlogon.exe services.exe)
  def score(%{dst: dst, src_path: path, access: access}) do
    (if dst in @targets, do: 50, else: 0) +
    (if String.contains?(String.downcase(path), "temp"), do: 30, else: 0) +
    (if access == :all, do: 20, else: 0)
  end
end

defmodule AEliteEstrangeira.Detection.ImageLoad do
  @phantom ~w(fxsst.dll)
  def suspect?(%{signed: signed, path: path, name: name}) do
    not signed or name in @phantom or
      not String.contains?(String.downcase(path), "system32")
  end
end

defmodule AEliteEstrangeira.Detection.LogonAnalysis do
  def brute_force?(failures, minutes), do: failures >= 10 and minutes <= 5
  def remote_spawn?(events) do
    kinds = Enum.map(events, & &1.kind)
    :logon_type3 in kinds and :process_created in kinds and
      Enum.find_index(kinds, &(&1 == :logon_type3)) < Enum.find_index(kinds, &(&1 == :process_created))
  end
end

defmodule AEliteEstrangeira.Detection.LateralMovement do
  @stages [:logon_type3, :special_logon, :binary_copied, :executed, :persistence]
  def stages(events) do
    present = Enum.filter(@stages, &(&1 in Enum.map(events, fn e -> e.kind end)))
    %{matched: length(present), suspect: length(present) >= 3}
  end
  def fan_out?(destinations), do: length(Enum.uniq(destinations)) >= 5
end

defmodule AEliteEstrangeira.Detection.Stack do
  def rare(observations, max_hosts \\ 3) do
    observations
    |> Enum.group_by(& &1.value_hash, & &1.host_hash)
    |> Enum.map(fn {value, hosts} -> {value, hosts |> Enum.uniq() |> length()} end)
    |> Enum.filter(fn {_, count} -> count <= max_hosts end)
    |> Enum.sort_by(fn {_, count} -> count end)
  end
end

defmodule AEliteEstrangeira.Detection.IocStore do
  def active?(ioc, now), do: ioc.expires_at > now
  def match(iocs, value_hash, now) do
    Enum.any?(iocs, &(&1.value_hash == value_hash and active?(&1, now)))
  end
end

defmodule AEliteEstrangeira.Detection.Hunt do
  def evaluate(hypothesis, evidence_count) do
    cond do
      evidence_count >= hypothesis.min_evidence -> :supported
      evidence_count == 0 -> :refuted
      true -> :inconclusive
    end
  end
end

defmodule AEliteEstrangeira.Detection.HostScore do
  def score(signals) do
    total = Enum.sum(Map.values(signals))
    tag =
      cond do
        Map.get(signals, :active_malware, 0) > 0 -> :red
        Map.get(signals, :persistence, 0) > 0 -> :blue
        Map.get(signals, :valid_logon_abuse, 0) > 0 -> :green
        true -> :none
      end
    %{score: total, tag: tag}
  end
end

defmodule AEliteEstrangeira.Detection.Incident do
  @stages [
    :preparation,
    :identification,
    :containment,
    :eradication,
    :reporting,
    :recovery,
    :remediation,
    :lessons
  ]

  def stages, do: @stages

  def transition(incident, :containment) do
    scope = Map.get(incident, :scope)

    if scope == %{} or is_nil(scope) do
      {:error, :no_scope}
    else
      advance(incident, :containment)
    end
  end

  def transition(incident, stage) when stage in @stages, do: advance(incident, stage)
  def transition(_incident, _stage), do: {:error, :unknown_stage}

  def gate(incident, stage) do
    []
    |> require(incident, stage, :containment, [
      :area_secured,
      :acquisition_write_blocked,
      :acquisition_hash_verified,
      :destination_media_sanitized,
      :forensic_backup_sealed,
      :evidence_copy_separate,
      :volatile_capture_decided,
      :credential_rotation_planned,
      :technical_report_current
    ])
    |> require(incident, stage, :eradication, [
      :cause_identified,
      :vector_closed,
      :neighbor_scan_completed,
      :vulnerability_scan_completed
    ])
    |> require(incident, stage, :reporting, [
      :technical_report_current,
      :management_report_current
    ])
    |> require(incident, stage, :recovery, [
      :eradication_complete,
      :restore_source_known_good,
      :integrity_diff_clean,
      :owner_approved_return,
      :recurrence_monitoring,
      :functionality_validated,
      :formal_report_ready
    ])
    |> require(incident, stage, :remediation, [
      :short_term_remediation_done,
      :long_term_remediation_planned,
      :root_cause_addressed
    ])
    |> require(incident, stage, :lessons, [
      :report_reviewed,
      :recommendations_sent,
      :follow_up_scheduled
    ])
    |> add_gap(
      stage == :containment and
        Map.get(incident, :isolation_decision, :undecided) == :undecided,
      :isolation_undecided
    )
    |> add_gap(
      stage == :containment and Map.get(incident, :severity, :medium) in [:high, :critical] and
        not Map.get(incident, :management_notified, false),
      :management_not_notified
    )
    |> add_gap(
      stage == :lessons and
        not (Map.get(incident, :consensus_reached, false) or
               Map.get(incident, :dissent_recorded, false)),
      :consensus_and_dissent_absent
    )
    |> add_gap(
      stage == :lessons and Map.get(incident, :preparation_updates, []) == [],
      :preparation_updates_absent
    )
  end

  defp advance(incident, stage) do
    current = Map.get(incident, :stage, :preparation)
    current_index = Enum.find_index(@stages, &(&1 == current))
    target_index = Enum.find_index(@stages, &(&1 == stage))

    cond do
      is_nil(current_index) ->
        {:error, :unknown_stage}

      target_index > current_index + 1 ->
        {:error, {:stage_skipped, Enum.at(@stages, current_index + 1)}}

      target_index < current_index ->
        {:error, {:stage_reversed, current}}

      true ->
        case gate(incident, stage) do
          [] -> {:ok, Map.put(incident, :stage, stage)}
          gaps -> {:error, {:gate_blocked, stage, gaps}}
        end
    end
  end

  defp require(gaps, incident, stage, stage, fields) do
    gaps ++ Enum.reject(fields, &Map.get(incident, &1, false))
  end

  defp require(gaps, _incident, _stage, _target, _fields), do: gaps

  defp add_gap(gaps, true, gap), do: gaps ++ [gap]
  defp add_gap(gaps, false, _gap), do: gaps
end

defmodule AEliteEstrangeira.Detection.Evidence do
  def seal(payload) do
    %{sha256: :crypto.hash(:sha256, payload) |> Base.encode16(case: :lower),
      sealed_at: DateTime.utc_now() |> DateTime.to_iso8601()}
  end
  def verify(payload, %{sha256: sha}), do: seal(payload).sha256 == sha
end

defmodule AEliteEstrangeira.Detection.LogIntegrity do
  def scan(records) do
    ids = Enum.map(records, & &1.record_id)
    %{
      cleared: Enum.any?(records, &(&1.event_id in [1102, 104])),
      gaps: Enum.zip(ids, tl(ids)) |> Enum.count(fn {a, b} -> b > a + 1 end),
      out_of_order: Enum.zip(records, tl(records)) |> Enum.count(fn {a, b} -> b.ts < a.ts end)
    }
  end
end

defmodule AEliteEstrangeira.Detection.Whitelist do
  def check(value, allowed) do
    cond do
      value in allowed -> :allow
      Enum.any?(allowed, &(distance(value, &1) <= 4)) -> :similar
      true -> :deny
    end
  end
  defp distance(a, b) do
    la = String.graphemes(a); lb = String.graphemes(b)
    rows = Enum.reduce(Enum.with_index(la, 1), [Enum.to_list(0..length(lb))], fn {ca, i}, [prev | _] = acc ->
      row = Enum.reduce(Enum.with_index(lb, 1), [i], fn {cb, j}, [left | _] = row_acc ->
        cost = if ca == cb, do: 0, else: 1
        [min(min(left + 1, Enum.at(prev, j) + 1), Enum.at(prev, j - 1) + cost) | row_acc]
      end) |> Enum.reverse()
      [row | acc]
    end)
    rows |> hd() |> List.last()
  end
end

defmodule AEliteEstrangeira.Detection.Baseline do
  @tracked [:path_hash, :content_hash, :mode]

  def diff(baseline, current) do
    base = Map.new(baseline, &{&1.name_hash, &1})
    seen = MapSet.new(current, & &1.name_hash)

    removed =
      baseline
      |> Enum.map(& &1.name_hash)
      |> Enum.reject(&MapSet.member?(seen, &1))

    Enum.reduce(current, %{unknown: [], known_changed: [], removed: removed}, fn item, acc ->
      cond do
        not Map.has_key?(base, item.name_hash) ->
          %{acc | unknown: [item.name_hash | acc.unknown]}

        changed?(base[item.name_hash], item) ->
          %{acc | known_changed: [item.name_hash | acc.known_changed]}

        true ->
          acc
      end
    end)
  end

  defp changed?(before, now) do
    Enum.any?(@tracked, fn field ->
      Map.has_key?(before, field) and Map.has_key?(now, field) and
        Map.fetch!(before, field) != Map.fetch!(now, field)
    end)
  end
end

defmodule AEliteEstrangeira.Detection.Coverage do
  def collapsed?(current, median), do: median > 0 and current / median < 0.2
  def volatility_rank(name) do
    cond do
      String.contains?(name, "prefetch") -> 1
      String.contains?(name, "dns") -> 2
      String.contains?(name, "arp") -> 3
      true -> 9
    end
  end
end

defmodule AEliteEstrangeira.Detection.CrossCheck do
  @families %{
    "userassist" => :registry_user,
    "recentdocs" => :registry_user,
    "recent_docs" => :registry_user,
    "shellbag" => :registry_user,
    "shellbags" => :registry_user,
    "muicache" => :registry_user,
    "typedpaths" => :registry_user,
    "typed_paths" => :registry_user,
    "opensavemru" => :registry_user,
    "open_save_mru" => :registry_user,
    "lastvisitedmru" => :registry_user,
    "last_visited_mru" => :registry_user,
    "runmru" => :registry_user,
    "run_mru" => :registry_user,
    "wordwheelquery" => :registry_user,
    "wordwheel_query" => :registry_user,
    "comdlg32" => :registry_user,
    "amcache" => :appcompat_programs,
    "amcache_hve" => :appcompat_programs,
    "recentfilecache" => :appcompat_programs,
    "recent_file_cache" => :appcompat_programs,
    "shimcache" => :registry_system,
    "appcompatcache" => :registry_system,
    "usbstor" => :registry_system,
    "mounteddevices" => :registry_system,
    "mounted_devices" => :registry_system,
    "prefetch" => :filesystem,
    "setupapi" => :filesystem,
    "thumbs" => :filesystem,
    "thumbs_db" => :filesystem,
    "thumbcache" => :filesystem,
    "thumbnail_cache" => :filesystem,
    "recycle_bin" => :filesystem,
    "recyclebin" => :filesystem,
    "lnk" => :filesystem,
    "shortcut" => :filesystem,
    "recent_shortcut" => :filesystem,
    "jumplist" => :filesystem,
    "jump_list" => :filesystem,
    "automatic_destinations" => :filesystem,
    "custom_destinations" => :filesystem,
    "mft" => :filesystem,
    "$mft" => :filesystem,
    "master_file_table" => :filesystem,
    "usn_journal" => :filesystem,
    "usnjrnl" => :filesystem,
    "$usnjrnl" => :filesystem,
    "i30" => :filesystem,
    "$i30" => :filesystem,
    "directory_index" => :filesystem,
    "ntfs" => :filesystem,
    "apfs" => :filesystem,
    "apfs_catalog" => :filesystem,
    "hfs_plus" => :filesystem,
    "hfsplus" => :filesystem,
    "hfs+" => :filesystem,
    "catalog_file" => :filesystem,
    "extent_overflow" => :filesystem,
    "allocation_file" => :filesystem,
    "fsevents" => :filesystem,
    "trash" => :filesystem,
    "xattr" => :filesystem,
    "xattrs" => :filesystem,
    "extended_attributes" => :filesystem,
    "recent_items" => :user_preferences,
    "recentitems" => :user_preferences,
    "com_apple_recentitems" => :user_preferences,
    "plist" => :user_preferences,
    "preferences_plist" => :user_preferences,
    "calendar" => :user_library,
    "ical" => :user_library,
    "calendar_cache" => :user_library,
    "contacts" => :user_library,
    "address_book" => :user_library,
    "addressbook" => :user_library,
    "itunes" => :user_library,
    "itunes_library" => :user_library,
    "music_library" => :user_library,
    "safari_history" => :browser_profile,
    "safari_cache" => :browser_profile,
    "safari_downloads" => :browser_profile,
    "safari_bookmarks" => :browser_profile,
    "browser_history" => :browser_profile,
    "browser_cache" => :browser_profile,
    "browser_cookies" => :browser_profile,
    "cookies" => :browser_profile,
    "browser_bookmarks" => :browser_profile,
    "bookmarks" => :browser_profile,
    "browser_favorites" => :browser_profile,
    "favorites" => :browser_profile,
    "browser_session" => :browser_profile,
    "session_restore" => :browser_profile,
    "browser_downloads" => :browser_profile,
    "downloads" => :browser_profile,
    "history" => :browser_profile,
    "cache" => :browser_profile,
    "places" => :browser_profile,
    "places_sqlite" => :browser_profile,
    "cookies_sqlite" => :browser_profile,
    "formhistory" => :browser_profile,
    "formhistory_sqlite" => :browser_profile,
    "favicons" => :browser_profile,
    "sessionstore" => :browser_profile,
    "session_store" => :browser_profile,
    "current_session" => :browser_profile,
    "current_tabs" => :browser_profile,
    "last_session" => :browser_profile,
    "last_tabs" => :browser_profile,
    "top_sites" => :browser_profile,
    "visited_links" => :browser_profile,
    "web_data" => :browser_profile,
    "login_data" => :browser_profile,
    "index_dat" => :browser_profile,
    "webcache" => :browser_profile,
    "event_log" => :event_log,
    "eventlog" => :event_log,
    "evtx" => :event_log,
    "security_log" => :event_log,
    "security_evtx" => :event_log,
    "system_log" => :event_log,
    "system_evtx" => :event_log,
    "application_log" => :event_log,
    "application_evtx" => :event_log,
    "winevt" => :event_log,
    "memory_image" => :memory_image,
    "pslist" => :memory_image,
    "psscan" => :memory_image,
    "pstree" => :memory_image,
    "dlllist" => :memory_image,
    "malfind" => :memory_image,
    "handles" => :memory_image,
    "modules" => :memory_image,
    "driverscan" => :memory_image,
    "netscan" => :memory_image,
    "cmdline" => :memory_image,
    "osxpmem" => :memory_image,
    "volatility" => :memory_image,
    "volatility3" => :memory_image,
    "rekall" => :memory_image,
    "winpmem" => :memory_image,
    "dumpit" => :memory_image,
    "magnet_ram_capture" => :memory_image,
    "ram_capture" => :memory_image,
    "memory_capture" => :memory_image,
    "memory_acquisition" => :memory_image,
    "hiberfil" => :memory_image,
    "hiberfil_sys" => :memory_image,
    "hibernation" => :memory_image,
    "hibernation_file" => :memory_image,
    "pagefile" => :memory_image,
    "pagefile_sys" => :memory_image,
    "swapfile" => :memory_image,
    "bulk_extractor" => :memory_image,
    "bulkextractor" => :memory_image,
    "strings" => :memory_image,
    "memory_strings" => :memory_image,
    "string_extraction" => :memory_image,
    "wordlist" => :memory_image,
    "histogram" => :memory_image,
    "eprocess" => :memory_image,
    "ethread" => :memory_image,
    "kprocess" => :memory_image,
    "peb" => :memory_image,
    "vad" => :memory_image,
    "vadinfo" => :memory_image,
    "vadtree" => :memory_image,
    "psxview" => :memory_image,
    "thrdscan" => :memory_image,
    "ldrmodules" => :memory_image,
    "connscan" => :memory_image,
    "sockscan" => :memory_image,
    "sockets" => :memory_image,
    "connections" => :memory_image,
    "apihooks" => :memory_image,
    "ssdt" => :memory_image,
    "idt" => :memory_image,
    "gdt" => :memory_image,
    "modscan" => :memory_image,
    "unloadedmodules" => :memory_image,
    "svcscan" => :memory_image,
    "hollowfind" => :memory_image,
    "driverirp" => :memory_image,
    "callbacks" => :memory_image,
    "hashdump" => :memory_image,
    "cachedump" => :memory_image,
    "hivelist" => :memory_image,
    "printkey" => :memory_image,
    "clipboard" => :memory_image,
    "procdump" => :memory_image,
    "crash_dump" => :memory_image,
    "memory_dmp" => :memory_image,
    "patchguard" => :memory_image,
    "ntoskrnl" => :memory_image,
    "ntoskrnl_exe" => :memory_image,
    "iokit" => :memory_image,
    "kernel_task" => :memory_image,
    "lookaside" => :memory_image,
    "pool_scan" => :memory_image,
    "bigpools" => :memory_image,
    "ios_backup" => :device_backup,
    "iphone_backup" => :device_backup,
    "ipad_backup" => :device_backup,
    "mobile_backup" => :device_backup,
    "icloud_backup" => :device_backup,
    "backup_manifest" => :device_backup,
    "sms" => :mobile_messages,
    "sms_db" => :mobile_messages,
    "imessage" => :mobile_messages,
    "messages_db" => :mobile_messages,
    "voicemail" => :mobile_messages,
    "voicemail_db" => :mobile_messages,
    "time_machine" => :system_backup,
    "timemachine" => :system_backup,
    "com_apple_timemachine" => :system_backup,
    "backupd" => :system_backup,
    "backupdb" => :system_backup,
    "backups_backupdb" => :system_backup,
    "time_machine_snapshot" => :system_backup,
    "local_snapshot" => :system_backup,
    "spotlight" => :spotlight_index,
    "spotlight_index" => :spotlight_index,
    "spotlight_metadata" => :spotlight_index,
    "spotlight_v100" => :spotlight_index,
    "metadata_store" => :spotlight_index,
    "mds" => :spotlight_index,
    "mdworker" => :spotlight_index,
    "keychain" => :credential_store,
    "login_keychain" => :credential_store,
    "login_keychain_db" => :credential_store,
    "keychain_db" => :credential_store,
    "system_keychain" => :credential_store,
    "icloud_keychain" => :credential_store,
    "squid" => :proxy_log,
    "squid_access_log" => :proxy_log,
    "squid_cache_log" => :proxy_log,
    "squid_store_log" => :proxy_log,
    "proxy_log" => :proxy_log,
    "proxy_access_log" => :proxy_log,
    "proxy_cache" => :proxy_log,
    "wireshark" => :packet_capture,
    "tshark" => :packet_capture,
    "tcpdump" => :packet_capture,
    "pcap" => :packet_capture,
    "pcapng" => :packet_capture,
    "packet_capture" => :packet_capture,
    "capture_file" => :packet_capture,
    "display_filter" => :packet_capture,
    "firewall" => :firewall_log,
    "firewall_log" => :firewall_log,
    "iptables" => :firewall_log,
    "iptables_log" => :firewall_log,
    "syslog" => :syslog_log,
    "syslog_log" => :syslog_log,
    "rsyslog" => :syslog_log,
    "syslog_ng" => :syslog_log,
    "auth_log" => :syslog_log,
    "secure_log" => :syslog_log,
    "messages_log" => :syslog_log,
    "var_log_messages" => :syslog_log,
    "netflow" => :netflow,
    "netflow_log" => :netflow,
    "nfdump" => :netflow,
    "nfcapd" => :netflow,
    "flow_record" => :netflow,
    "flow_records" => :netflow,
    "netflow_exporter" => :netflow,
    "ipfix" => :netflow,
    "sflow" => :netflow,
    "moloch" => :packet_capture,
    "arkime" => :packet_capture,
    "moloch_session" => :packet_capture,
    "arkime_session" => :packet_capture,
    "session_fields" => :packet_capture,
    "wireless_capture" => :packet_capture,
    "wireless_frames" => :packet_capture,
    "80211_capture" => :packet_capture,
    "airodump" => :packet_capture,
    "airodump_ng" => :packet_capture,
    "kismet" => :packet_capture,
    "aircrack" => :packet_capture,
    "aircrack_ng" => :packet_capture,
    "vmware" => :virtual_machine_image,
    "vmware_workstation" => :virtual_machine_image,
    "virtual_machine" => :virtual_machine_image,
    "vm_image" => :virtual_machine_image,
    "vmdk" => :virtual_machine_image,
    "vmx" => :virtual_machine_image,
    "vm_snapshot" => :virtual_machine_image,
    "vmware_snapshot" => :virtual_machine_image,
    "shared_folders" => :virtual_machine_image,
    "vmware_shared_folders" => :virtual_machine_image,
    "dashboard" => :aggregated_index,
    "siem_dashboard" => :aggregated_index,
    "kibana" => :aggregated_index,
    "kibana_dashboard" => :aggregated_index,
    "elasticsearch" => :aggregated_index,
    "elastic" => :aggregated_index,
    "logstash" => :aggregated_index,
    "aggregated_index" => :aggregated_index,
    "networkminer" => :packet_capture,
    "network_miner" => :packet_capture,
    "tcpflow" => :packet_capture,
    "tcpflow_streams" => :packet_capture,
    "tcpxtract" => :packet_capture,
    "ngrep" => :packet_capture,
    "assembled_files" => :packet_capture,
    "ja3" => :packet_capture,
    "ja3_fingerprint" => :packet_capture,
    "ioc" => :threat_intelligence,
    "iocs" => :threat_intelligence,
    "ioc_store" => :threat_intelligence,
    "indicator" => :threat_intelligence,
    "indicators" => :threat_intelligence,
    "indicator_feed" => :threat_intelligence,
    "intel_feed" => :threat_intelligence,
    "threat_intelligence" => :threat_intelligence,
    "threat_intel" => :threat_intelligence,
    "virustotal" => :threat_intelligence,
    "virus_total" => :threat_intelligence,
    "vt_report" => :threat_intelligence,
    "malware_reputation" => :threat_intelligence,
    "hash_reputation" => :threat_intelligence,
    "file_reputation" => :threat_intelligence,
    "reputation_lookup" => :threat_intelligence,
    "proxy_chain" => :proxy_log,
    "proxy_hop" => :proxy_log,
    "proxy_hops" => :proxy_log,
    "chain_of_proxies" => :proxy_log,
    "whois" => :threat_intelligence,
    "whois_record" => :threat_intelligence,
    "domain_registration" => :threat_intelligence,
    "registrant" => :threat_intelligence,
    "registrant_record" => :threat_intelligence,
    "domaintools" => :threat_intelligence,
    "domain_tools" => :threat_intelligence,
    "maltego" => :threat_intelligence,
    "maltego_transform" => :threat_intelligence,
    "maltego_transforms" => :threat_intelligence,
    "transform_result" => :threat_intelligence,
    "yara" => :yara_rule,
    "yara_rule" => :yara_rule,
    "yara_rules" => :yara_rule,
    "yara_match" => :yara_rule,
    "yara_scan" => :yara_rule,
    "rule_strings" => :yara_rule,
    "rule_condition" => :yara_rule,
    "stix" => :threat_intelligence,
    "stix_bundle" => :threat_intelligence,
    "stix_object" => :threat_intelligence,
    "stix_objects" => :threat_intelligence,
    "taxii" => :threat_intelligence,
    "taxii_feed" => :threat_intelligence,
    "taxii_collection" => :threat_intelligence,
    "intel_sharing" => :threat_intelligence,
    "information_sharing" => :threat_intelligence,
    "shared_intel" => :threat_intelligence,
    "peinfo" => :pe_static_analysis,
    "pe_info" => :pe_static_analysis,
    "pe_header" => :pe_static_analysis,
    "pe_headers" => :pe_static_analysis,
    "pe_sections" => :pe_static_analysis,
    "pe_imports" => :pe_static_analysis,
    "pe_exports" => :pe_static_analysis,
    "import_table" => :pe_static_analysis,
    "export_table" => :pe_static_analysis,
    "dos_header" => :pe_static_analysis,
    "optional_header" => :pe_static_analysis,
    "static_analysis" => :pe_static_analysis,
    "certificate" => :threat_intelligence,
    "tls_certificate" => :threat_intelligence,
    "ssl_certificate" => :threat_intelligence,
    "x509" => :threat_intelligence,
    "x509_certificate" => :threat_intelligence,
    "cert_orgname" => :threat_intelligence,
    "certificate_org" => :threat_intelligence,
    "certificate_organization" => :threat_intelligence,
    "entity_graph" => :threat_intelligence,
    "maltego_graph" => :threat_intelligence,
    "graph_import" => :threat_intelligence,
    "entity_import" => :threat_intelligence,
    "imported_entities" => :threat_intelligence,
    "entity_properties" => :threat_intelligence,
    "campaign" => :threat_intelligence,
    "campaign_analysis" => :threat_intelligence,
    "attribution" => :threat_intelligence,
    "attribution_analysis" => :threat_intelligence,
    "temporal_analysis" => :threat_intelligence,
    "mobile_acquisition" => :mobile_acquisition,
    "device_acquisition" => :mobile_acquisition,
    "smartphone_acquisition" => :mobile_acquisition,
    "physical_acquisition" => :mobile_acquisition,
    "logical_acquisition" => :mobile_acquisition,
    "file_system_acquisition" => :mobile_acquisition,
    "filesystem_acquisition" => :mobile_acquisition,
    "android_acquisition" => :mobile_acquisition,
    "ios_acquisition" => :mobile_acquisition,
    "axiom" => :mobile_acquisition,
    "sqlite" => :sqlite_database,
    "sqlite_db" => :sqlite_database,
    "sqlite_database" => :sqlite_database,
    "sqlite_file" => :sqlite_database,
    "sqlite_wal" => :sqlite_database,
    "wal_file" => :sqlite_database,
    "sqlite_shm" => :sqlite_database,
    "android_backup" => :device_backup,
    "android_backup_file" => :device_backup,
    "google_cloud_backup" => :device_backup,
    "cloud_backup" => :device_backup,
    "mmssms" => :mobile_messages,
    "mmssms_db" => :mobile_messages,
    "call_log" => :mobile_messages,
    "call_logs" => :mobile_messages,
    "adb" => :mobile_acquisition,
    "android_debug_bridge" => :mobile_acquisition,
    "cellebrite" => :mobile_acquisition,
    "physical_analyzer" => :mobile_acquisition,
    "apple_file_connection" => :mobile_acquisition,
    "afc" => :mobile_acquisition,
    "encrypted_backup" => :device_backup,
    "backup_encryption" => :device_backup,
    "backup_password" => :device_backup,
    "manifest_db" => :device_backup,
    "manifest_plist" => :device_backup,
    "info_plist" => :device_backup,
    "status_plist" => :device_backup,
    "apk" => :mobile_app_analysis,
    "apk_file" => :mobile_app_analysis,
    "apk_analysis" => :mobile_app_analysis,
    "classes_dex" => :mobile_app_analysis,
    "dex_file" => :mobile_app_analysis,
    "android_manifest" => :mobile_app_analysis,
    "androidmanifest_xml" => :mobile_app_analysis,
    "smali" => :mobile_app_analysis,
    "jadx" => :mobile_app_analysis,
    "apktool" => :mobile_app_analysis,
    "ipa" => :mobile_app_analysis,
    "ipa_file" => :mobile_app_analysis,
    "ios_app_bundle" => :mobile_app_analysis,
    "app_bundle" => :mobile_app_analysis,
    "viber" => :mobile_messages,
    "viber_db" => :mobile_messages,
    "zvibermessage" => :mobile_messages,
    "snapchat" => :mobile_messages,
    "snapchat_db" => :mobile_messages,
    "whatsapp" => :mobile_messages,
    "msgstore" => :mobile_messages,
    "msgstore_db" => :mobile_messages,
    "telegram" => :mobile_messages,
    "signal" => :mobile_messages,
    "location_db" => :device_location,
    "device_location" => :device_location,
    "gps" => :device_location,
    "gps_coordinates" => :device_location,
    "geolocation" => :device_location,
    "location_coordinates" => :device_location,
    "cell_location" => :device_location,
    "private_browsing" => :browser_profile,
    "incognito" => :browser_profile,
    "private_tab" => :browser_profile,
    "facebook" => :mobile_messages,
    "facebook_db" => :mobile_messages,
    "messenger" => :mobile_messages,
    "messenger_db" => :mobile_messages,
    "ileapp" => :mobile_acquisition,
    "apollo" => :mobile_acquisition,
    "userdata" => :mobile_acquisition,
    "userdata_partition" => :mobile_acquisition,
    "user_data_partition" => :mobile_acquisition,
    "application_database" => :sqlite_database,
    "app_database" => :sqlite_database,
    "app_db" => :sqlite_database,
    "zmessage" => :mobile_messages,
    "zattachment" => :mobile_messages,
    "message_attachment" => :mobile_messages,
    "chrome_history" => :browser_profile,
    "chrome_cache" => :browser_profile,
    "chrome_downloads" => :browser_profile,
    "procmon" => :malware_dynamic_analysis,
    "process_monitor" => :malware_dynamic_analysis,
    "inetsim" => :malware_dynamic_analysis,
    "remnux" => :malware_dynamic_analysis,
    "dynamic_analysis" => :malware_dynamic_analysis,
    "behavioral_analysis" => :malware_dynamic_analysis,
    "malware_sandbox" => :malware_dynamic_analysis,
    "sandbox_analysis" => :malware_dynamic_analysis,
    "ida" => :pe_static_analysis,
    "ida_pro" => :pe_static_analysis,
    "ghidra" => :pe_static_analysis,
    "disassembly" => :pe_static_analysis,
    "disassembler" => :pe_static_analysis,
    "decompiler" => :pe_static_analysis,
    "decompilation" => :pe_static_analysis,
    "reverse_engineering" => :pe_static_analysis,
    "code_analysis" => :pe_static_analysis,
    "function_graph" => :pe_static_analysis,
    "control_flow_graph" => :pe_static_analysis,
    "basic_block" => :pe_static_analysis,
    "assembly" => :pe_static_analysis,
    "assembly_code" => :pe_static_analysis,
    "debugger" => :malware_dynamic_analysis,
    "windbg" => :malware_dynamic_analysis,
    "x64dbg" => :malware_dynamic_analysis,
    "ollydbg" => :malware_dynamic_analysis,
    "breakpoint" => :malware_dynamic_analysis,
    "fiddler" => :proxy_log,
    "fiddler_capture" => :proxy_log,
    "http_proxy" => :proxy_log,
    "web_debugger" => :proxy_log,
    "burp" => :proxy_log,
    "burp_suite" => :proxy_log,
    "javascript" => :script_analysis,
    "jscript" => :script_analysis,
    "vbscript" => :script_analysis,
    "malicious_script" => :script_analysis,
    "script_analysis" => :script_analysis,
    "script_deobfuscation" => :script_analysis,
    "spidermonkey" => :script_analysis,
    "office_macro" => :office_document_analysis,
    "macro" => :office_document_analysis,
    "macros" => :office_document_analysis,
    "vba" => :office_document_analysis,
    "vba_macro" => :office_document_analysis,
    "vbaproject" => :office_document_analysis,
    "vbaproject_bin" => :office_document_analysis,
    "oledump" => :office_document_analysis,
    "olevba" => :office_document_analysis,
    "oletools" => :office_document_analysis,
    "ole_stream" => :office_document_analysis,
    "embedded_object" => :office_document_analysis,
    "embedded_objects" => :office_document_analysis,
    "office_document" => :office_document_analysis,
    "malicious_document" => :office_document_analysis,
    "document_analysis" => :office_document_analysis,
    "shellcode" => :shellcode_analysis,
    "shellcode_analysis" => :shellcode_analysis,
    "scdbg" => :shellcode_analysis,
    "shellcode2exe" => :shellcode_analysis,
    "upx" => :pe_static_analysis,
    "bytehist" => :pe_static_analysis,
    "packer" => :pe_static_analysis,
    "packed" => :pe_static_analysis,
    "packed_file" => :pe_static_analysis,
    "packer_detection" => :pe_static_analysis,
    "entropy_analysis" => :pe_static_analysis,
    "unpacking" => :malware_dynamic_analysis,
    "unpacked" => :malware_dynamic_analysis,
    "unpacked_specimen" => :malware_dynamic_analysis,
    "memory_unpacking" => :malware_dynamic_analysis,
    "virtualalloc" => :malware_dynamic_analysis,
    "virtualallocex" => :malware_dynamic_analysis,
    "writeprocessmemory" => :malware_dynamic_analysis,
    "readprocessmemory" => :malware_dynamic_analysis,
    "createremotethread" => :malware_dynamic_analysis,
    "openprocess" => :malware_dynamic_analysis,
    "process_injection" => :malware_dynamic_analysis,
    "code_injection" => :malware_dynamic_analysis,
    "remote_thread" => :malware_dynamic_analysis,
    "isdebuggerpresent" => :pe_static_analysis,
    "ntqueryinformationprocess" => :pe_static_analysis,
    "anti_debug" => :pe_static_analysis,
    "anti_debugging" => :pe_static_analysis,
    "debugger_check" => :pe_static_analysis,
    "floss" => :pe_static_analysis,
    "floss_strings" => :pe_static_analysis,
    "decoded_strings" => :pe_static_analysis,
    "stack_strings" => :pe_static_analysis,
    "powershell" => :script_analysis,
    "powershell_script" => :script_analysis,
    "ps_script" => :script_analysis,
    "script_block" => :script_analysis,
    "virtualprotect" => :malware_dynamic_analysis,
    "virtualprotectex" => :malware_dynamic_analysis,
    "process_explorer" => :malware_dynamic_analysis,
    "procexp" => :malware_dynamic_analysis,
    "hardware_breakpoint" => :malware_dynamic_analysis,
    "exception_handler" => :malware_dynamic_analysis,
    "seh" => :malware_dynamic_analysis,
    "memory_region" => :malware_dynamic_analysis,
    "injected_process" => :malware_dynamic_analysis,
    "dll_injection" => :malware_dynamic_analysis,
    "process_hollowing" => :malware_dynamic_analysis,
    "rtfdump" => :office_document_analysis,
    "rtf_document" => :office_document_analysis,
    "oleid" => :office_document_analysis,
    "oleobj" => :office_document_analysis,
    "olemeta" => :office_document_analysis,
    "ole_package" => :office_document_analysis
  }

  def process(executions) when is_list(executions) do
    {kept, _seen, duplicates, invalid, unmapped} =
      Enum.reduce(executions, {[], MapSet.new(), 0, 0, 0}, fn execution,
                                                              {kept, seen, duplicates, invalid,
                                                               unmapped} ->
        case normalize_execution(execution) do
          {:ok, normalized} ->
            key = {normalized.process_hash, normalized.family}

            cond do
              MapSet.member?(seen, key) ->
                {kept, seen, duplicates + 1, invalid, unmapped}

              normalized.mapped ->
                {[normalized | kept], MapSet.put(seen, key), duplicates, invalid, unmapped}

              true ->
                {[normalized | kept], MapSet.put(seen, key), duplicates, invalid, unmapped + 1}
            end

          :error ->
            {kept, seen, duplicates, invalid + 1, unmapped}
        end
      end)

    %{
      executions: Enum.reverse(kept),
      input: length(executions),
      duplicates: duplicates,
      invalid: invalid,
      unmapped: unmapped
    }
  end

  def blind_spots(executions) when is_list(executions) do
    executions |> process() |> blind_spots_from()
  end

  def assess(executions) when is_list(executions) do
    processed = process(executions)
    blind_spots = blind_spots_from(processed)
    processes = processed.executions |> Enum.map(& &1.process_hash) |> Enum.uniq() |> length()
    complete = processed.invalid == 0
    verified = processed.unmapped == 0

    gaps =
      []
      |> then(fn gaps ->
        if processed.invalid > 0,
          do: gaps ++ ["#{processed.invalid} execution record(s) had no usable process hash and were dropped; collect them again with the hash."],
          else: gaps
      end)
      |> then(fn gaps ->
        if processed.unmapped > 0,
          do: gaps ++ ["#{processed.unmapped} source value(s) could not be mapped to a known family; map them before treating corroboration as settled."],
          else: gaps
      end)

    assessment =
      AEliteEstrangeira.Detection.Phases.assessment(%{
        complete: complete,
        verified: verified,
        subject: "the blind-spot list is complete for the collected executions",
        timeframe: "at the time of this check",
        known: [
          "#{processes} process(es) and #{length(processed.executions)} normalized execution record(s) were checked.",
          "#{length(blind_spots)} process(es) rest on fewer than two source families."
        ],
        unknown: ["executions that were never collected cannot appear in this check."],
        gaps: gaps
      })

    %{
      blind_spots: blind_spots,
      processes: processes,
      processing: Map.delete(processed, :executions),
      assessment: assessment
    }
  end

  defp blind_spots_from(processed) do
    processed.executions
    |> Enum.group_by(& &1.process_hash, & &1.family)
    |> Enum.filter(fn {_, families} ->
      families |> Enum.reject(&is_nil/1) |> Enum.uniq() |> length() < 2
    end)
    |> Enum.map(fn {hash, _} -> hash end)
    |> Enum.sort()
  end

  defp normalize_execution(execution) when is_map(execution) do
    hash = Map.get(execution, :process_hash) || Map.get(execution, "process_hash")
    source = Map.get(execution, :source) || Map.get(execution, "source")

    if is_binary(hash) and String.trim(hash) != "" do
      family = family(source)

      {:ok,
       %{
         process_hash: hash |> String.trim() |> String.downcase(),
         family: family,
         mapped: is_atom(family) and not is_nil(family)
       }}
    else
      :error
    end
  end

  defp normalize_execution(_execution), do: :error

  defp family(nil), do: nil

  defp family(source) do
    name =
      source
      |> to_string()
      |> String.trim()
      |> String.downcase()
      |> String.replace(["-", " ", "."], "_")

    if name == "", do: nil, else: Map.get(@families, name, name)
  end
end

defmodule AEliteEstrangeira.Detection.PhaseScore do
  @weights %{recon: 1, exec: 3, persistence: 4, lateral: 5, exfiltration: 5}
  def score(phase, rare?), do: Map.get(@weights, phase, 0) * if(rare?, do: 2, else: 1)
end

