defmodule AEliteEstrangeira.Detection.CourseTechniquesTest do
  use ExUnit.Case, async: true
  alias AEliteEstrangeira.Detection.{Aggregate, Baseline, Coverage, CrossCheck, Dedupe, Enrich, Event, Evidence, FrequencyScore, HostScore, Hunt, Incident, Injection, IocStore, LateralMovement, LogIntegrity, LogPipeline, Lolbin, Multiline, PhaseScore, SpillQueue, Stack, Whitelist}

  test "canonical timestamp and pipeline drop reasons" do
    assert Event.normalize_ts(0) == "1970-01-01T00:00:00Z"
    result = LogPipeline.run(["ok", "", "healthcheck"], drop: ["healthcheck"])
    assert length(result.kept) == 1
    assert result.dropped == %{empty: 1, rule: 1}
  end

  test "multiline and dedupe" do
    assert Multiline.join(["2026-01-01 start", "  trace", "2026-01-01 next"]) |> length() == 2
    assert [%{repeat_count: 3}] = Dedupe.collapse(["a", "a", "a"])
  end

  test "enrichment and frequency" do
    assert Enrich.classify_ip("192.168.1.1") == :private
    assert Enrich.parse_syslog_pri("<134>msg") == %{facility: 16, severity: 6}
    assert Enrich.registered_part("a.b.example.com") == "example.com"
    assert FrequencyScore.score("theinternational") > FrequencyScore.score("xqzjkwvbnm")
  end

  test "aggregation top tail repetition" do
    events = [%{ts: 1, k: "a"}, %{ts: 2, k: "a"}, %{ts: 3, k: "b"}]
    assert Aggregate.top_keys(events, & &1.k, 1) == [{"a", 2}]
    assert Aggregate.long_tail(events, & &1.k) == [{"b", 1}]
    assert Aggregate.repetition([0, 10, 20], 3, 60).triggered
  end

  test "spill queue drains in order" do
    dir = Path.join(System.tmp_dir!(), "spill-#{:erlang.unique_integer([:positive])}")
    SpillQueue.enqueue(dir, "one")
    assert SpillQueue.drain(dir, & &1) == ["one"]
    File.rm_rf!(dir)
  end

  test "endpoint checks" do
    assert Lolbin.check("winword.exe", "powershell.exe") == {:flag, :wrong_parent}
    assert Lolbin.check("explorer.exe", "vssadmin.exe") == {:watch, :legitimate_tool}
    assert Lolbin.check("explorer.exe", "bcdedit.exe") == {:watch, :legitimate_tool}
    assert Lolbin.check("explorer.exe", "wbadmin.exe") == {:watch, :legitimate_tool}
    assert Lolbin.check("explorer.exe", "ntdsutil.exe") == {:watch, :legitimate_tool}
    assert Lolbin.check("explorer.exe", "procdump.exe") == {:watch, :legitimate_tool}
    assert Lolbin.check("explorer.exe", "rundll32.exe") == {:watch, :legitimate_tool}
    assert Lolbin.check("explorer.exe", "winrs.exe") == {:watch, :legitimate_tool}
    assert Injection.score(%{dst: "lsass.exe", src_path: "C:/Temp/x", access: :all}) == 100
    assert LateralMovement.stages([%{kind: :logon_type3}, %{kind: :special_logon}, %{kind: :executed}]).suspect
    assert Stack.rare([%{value_hash: "v", host_hash: "h1"}]) == [{"v", 1}]
    assert IocStore.match([%{value_hash: "v", expires_at: 10}], "v", 5)
    refute IocStore.match([%{value_hash: "v", expires_at: 10}], "v", 15)
    assert Hunt.evaluate(%{min_evidence: 2}, 2) == :supported
    assert HostScore.score(%{valid_logon_abuse: 3}).tag == :green
    assert Incident.transition(%{scope: %{}, stage: :identification}, :containment) == {:error, :no_scope}

    assert Incident.stages() == [
             :preparation,
             :identification,
             :containment,
             :eradication,
             :reporting,
             :recovery,
             :remediation,
             :lessons
           ]

    assert Incident.transition(%{scope: %{host: "h"}, stage: :preparation}, :recovery) ==
             {:error, {:stage_skipped, :identification}}

    contained = %{
      scope: %{host: "h"},
      stage: :identification,
      severity: :high,
      area_secured: true,
      acquisition_write_blocked: true,
      acquisition_hash_verified: true,
      destination_media_sanitized: true,
      forensic_backup_sealed: true,
      evidence_copy_separate: true,
      volatile_capture_decided: true,
      isolation_decision: :host_off_network,
      credential_rotation_planned: true,
      technical_report_current: true,
      management_notified: true
    }

    assert {:ok, %{stage: :containment}} = Incident.transition(contained, :containment)

    assert {:error, {:gate_blocked, :containment, gaps}} =
             Incident.transition(%{contained | forensic_backup_sealed: false}, :containment)

    assert :forensic_backup_sealed in gaps

    assert {:error, {:gate_blocked, :containment, write_gaps}} =
             Incident.transition(%{contained | acquisition_write_blocked: false}, :containment)

    assert :acquisition_write_blocked in write_gaps

    assert {:error, {:gate_blocked, :containment, hash_gaps}} =
             Incident.transition(%{contained | acquisition_hash_verified: false}, :containment)

    assert :acquisition_hash_verified in hash_gaps

    assert {:error, {:gate_blocked, :containment, media_gaps}} =
             Incident.transition(%{contained | destination_media_sanitized: false}, :containment)

    assert :destination_media_sanitized in media_gaps

    recovering = %{
      scope: %{host: "h"},
      stage: :reporting,
      eradication_complete: true,
      restore_source_known_good: true,
      integrity_diff_clean: true,
      owner_approved_return: true,
      recurrence_monitoring: true,
      functionality_validated: true,
      formal_report_ready: true
    }

    assert {:ok, %{stage: :recovery}} = Incident.transition(recovering, :recovery)

    assert {:error, {:gate_blocked, :recovery, recovery_gaps}} =
             Incident.transition(%{recovering | owner_approved_return: false}, :recovery)

    assert :owner_approved_return in recovery_gaps

    closing = %{
      scope: %{host: "h"},
      stage: :remediation,
      report_reviewed: true,
      dissent_recorded: true,
      recommendations_sent: true,
      follow_up_scheduled: true,
      preparation_updates: [:detect_faster]
    }

    assert {:ok, %{stage: :lessons}} = Incident.transition(closing, :lessons)

    assert {:error, {:gate_blocked, :lessons, lesson_gaps}} =
             Incident.transition(%{closing | preparation_updates: []}, :lessons)

    assert :preparation_updates_absent in lesson_gaps
    assert Evidence.verify("x", Evidence.seal("x"))
    assert LogIntegrity.scan([%{record_id: 1, event_id: 1, ts: 1}, %{record_id: 4, event_id: 1102, ts: 2}]).cleared
    assert Whitelist.check("SCM Event Consumer", ["SCM Event Log Consumer"]) == :similar
    assert Baseline.diff([%{name_hash: "a", path_hash: "p1"}], [%{name_hash: "a", path_hash: "p2"}]).known_changed == ["a"]
    assert Baseline.diff([%{name_hash: "a", path_hash: "p1", content_hash: "c1", mode: 0o644}], [%{name_hash: "a", path_hash: "p1", content_hash: "c2", mode: 0o644}]).known_changed == ["a"]
    assert Baseline.diff([%{name_hash: "a", path_hash: "p1", mode: 0o644}], [%{name_hash: "a", path_hash: "p1", mode: 0o666}]).known_changed == ["a"]
    assert Baseline.diff([%{name_hash: "a", path_hash: "p1"}, %{name_hash: "b", path_hash: "p2"}], [%{name_hash: "a", path_hash: "p1"}]).removed == ["b"]
    assert Baseline.diff([%{name_hash: "a", path_hash: "p1"}], [%{name_hash: "a", path_hash: "p1"}]) == %{unknown: [], known_changed: [], removed: []}
    assert Coverage.collapsed?(10, 100)
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :a}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :userassist}, %{process_hash: "p", source: "RecentDocs"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :userassist}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :lnk}, %{process_hash: "p", source: "shortcut"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: nil}, %{process_hash: "p", source: :prefetch}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :shimcache}, %{process_hash: "p", source: :amcache}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :thumbs_db}, %{process_hash: "p", source: :prefetch}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "Recycle Bin"}, %{process_hash: "p", source: :lnk}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :usbstor}, %{process_hash: "p", source: :shimcache}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :thumbcache}, %{process_hash: "p", source: :userassist}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :browser_history}, %{process_hash: "p", source: "Browser Cache"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :cookies}, %{process_hash: "p", source: :bookmarks}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :browser_history}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :places_sqlite}, %{process_hash: "p", source: "Cookies.sqlite"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :history}, %{process_hash: "p", source: "Current Session"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :sessionstore}, %{process_hash: "p", source: :downloads}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :runmru}, %{process_hash: "p", source: :userassist}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "WordWheelQuery"}, %{process_hash: "p", source: :recentdocs}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "Amcache.hve"}, %{process_hash: "p", source: :recentfilecache}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :amcache}, %{process_hash: "p", source: :userassist}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "Security.evtx"}, %{process_hash: "p", source: :system_log}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :security_log}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :pslist}, %{process_hash: "p", source: :psscan}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :malfind}, %{process_hash: "p", source: "Memory Image"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :pslist}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "$MFT"}, %{process_hash: "p", source: :prefetch}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "$I30"}, %{process_hash: "p", source: :usn_journal}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :apfs_catalog}, %{process_hash: "p", source: "Catalog File"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "HFS+"}, %{process_hash: "p", source: :fsevents}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :mft}, %{process_hash: "p", source: :userassist}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :trash}, %{process_hash: "p", source: "Extended Attributes"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :xattr}, %{process_hash: "p", source: :fsevents}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :safari_history}, %{process_hash: "p", source: "Safari Cache"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :safari_downloads}, %{process_hash: "p", source: :bookmarks}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :recent_items}, %{process_hash: "p", source: "com.apple.recentitems"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :recent_items}, %{process_hash: "p", source: :safari_history}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :calendar}, %{process_hash: "p", source: "Address Book"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :contacts}, %{process_hash: "p", source: :itunes_library}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :calendar}, %{process_hash: "p", source: :safari_history}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :backupd}, %{process_hash: "p", source: "Backups.backupdb"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :time_machine_snapshot}, %{process_hash: "p", source: "com.apple.TimeMachine"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :spotlight}, %{process_hash: "p", source: "Spotlight-V100"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :metadata_store}, %{process_hash: "p", source: :mdworker}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :time_machine}, %{process_hash: "p", source: :spotlight}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :volatility}, %{process_hash: "p", source: :osxpmem}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :ios_backup}, %{process_hash: "p", source: "iCloud Backup"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :iphone_backup}, %{process_hash: "p", source: :backup_manifest}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :ios_backup}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :sms_db}, %{process_hash: "p", source: "iMessage"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :voicemail}, %{process_hash: "p", source: "SMS.db"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :sms}, %{process_hash: "p", source: :safari_history}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :keychain}, %{process_hash: "p", source: "login.keychain-db"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :system_keychain}, %{process_hash: "p", source: "iCloud Keychain"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :keychain}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :rekall}, %{process_hash: "p", source: :volatility}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "hiberfil.sys"}, %{process_hash: "p", source: :pslist}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "pagefile.sys"}, %{process_hash: "p", source: :winpmem}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :rekall}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :bulk_extractor}, %{process_hash: "p", source: :strings}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :eprocess}, %{process_hash: "p", source: :pslist}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :vadinfo}, %{process_hash: "p", source: "Memory Strings"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :bulk_extractor}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :connscan}, %{process_hash: "p", source: :netscan}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :apihooks}, %{process_hash: "p", source: :malfind}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :modscan}, %{process_hash: "p", source: :driverscan}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :svcscan}, %{process_hash: "p", source: :pslist}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :connscan}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :hashdump}, %{process_hash: "p", source: :hivelist}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :clipboard}, %{process_hash: "p", source: :pslist}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :procdump}, %{process_hash: "p", source: "Crash Dump"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :hashdump}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :patchguard}, %{process_hash: "p", source: "ntoskrnl.exe"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :iokit}, %{process_hash: "p", source: :pslist}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :patchguard}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :squid}, %{process_hash: "p", source: "Squid Access Log"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :proxy_access_log}, %{process_hash: "p", source: :squid_cache_log}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :squid}, %{process_hash: "p", source: :browser_history}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :wireshark}, %{process_hash: "p", source: "Packet Capture"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :tshark}, %{process_hash: "p", source: :pcapng}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :tcpdump}, %{process_hash: "p", source: :display_filter}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :iptables}, %{process_hash: "p", source: "Firewall Log"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :wireshark}, %{process_hash: "p", source: :iptables}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :wireshark}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :syslog}, %{process_hash: "p", source: "auth.log"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :rsyslog}, %{process_hash: "p", source: "Syslog-NG"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :netflow}, %{process_hash: "p", source: :nfdump}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :nfcapd}, %{process_hash: "p", source: "Flow Records"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :syslog}, %{process_hash: "p", source: :netflow}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :netflow}, %{process_hash: "p", source: :wireshark}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :moloch}, %{process_hash: "p", source: :pcap}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :arkime}, %{process_hash: "p", source: "Session Fields"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :airodump_ng}, %{process_hash: "p", source: "Wireless Capture"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :kismet}, %{process_hash: "p", source: :wireshark}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :moloch}, %{process_hash: "p", source: :netflow}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :kismet}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :vmware}, %{process_hash: "p", source: :vmdk}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :vm_snapshot}, %{process_hash: "p", source: "Shared Folders"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :dashboard}, %{process_hash: "p", source: :kibana}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :elasticsearch}, %{process_hash: "p", source: :logstash}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :vmware}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :dashboard}, %{process_hash: "p", source: :netflow}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :networkminer}, %{process_hash: "p", source: :pcap}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :tcpflow}, %{process_hash: "p", source: "TCPxtract"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :ngrep}, %{process_hash: "p", source: :ja3_fingerprint}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :indicator_feed}, %{process_hash: "p", source: "IOC Store"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :threat_intelligence}, %{process_hash: "p", source: :indicators}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :networkminer}, %{process_hash: "p", source: :netflow}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :indicator_feed}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :virustotal}, %{process_hash: "p", source: "Hash Reputation"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :virustotal}, %{process_hash: "p", source: :indicator_feed}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :proxy_chain}, %{process_hash: "p", source: "Proxy Access Log"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :virustotal}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :whois}, %{process_hash: "p", source: "Registrant Record"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :domaintools}, %{process_hash: "p", source: :maltego_transform}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :whois}, %{process_hash: "p", source: :indicator_feed}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :yara}, %{process_hash: "p", source: "Rule Strings"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :yara_match}, %{process_hash: "p", source: :rule_condition}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :whois}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :yara}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :taxii}, %{process_hash: "p", source: "STIX Bundle"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :taxii_feed}, %{process_hash: "p", source: :indicator_feed}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :peinfo}, %{process_hash: "p", source: "PE Header"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :import_table}, %{process_hash: "p", source: :pe_sections}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :taxii}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :peinfo}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :tls_certificate}, %{process_hash: "p", source: "Cert OrgName"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :x509_certificate}, %{process_hash: "p", source: :whois}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :entity_graph}, %{process_hash: "p", source: "Imported Entities"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :maltego_graph}, %{process_hash: "p", source: :maltego_transform}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :tls_certificate}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :entity_graph}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :campaign}, %{process_hash: "p", source: "Attribution Analysis"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :campaign_analysis}, %{process_hash: "p", source: :indicator_feed}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :physical_acquisition}, %{process_hash: "p", source: "Logical Acquisition"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :axiom}, %{process_hash: "p", source: :android_acquisition}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :sqlite}, %{process_hash: "p", source: "SQLite-WAL"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :sqlite_database}, %{process_hash: "p", source: :sqlite_shm}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :campaign}, %{process_hash: "p", source: :prefetch}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :physical_acquisition}, %{process_hash: "p", source: :sqlite}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :android_backup}, %{process_hash: "p", source: "Google Cloud Backup"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :android_backup}, %{process_hash: "p", source: :ios_backup}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :mmssms_db}, %{process_hash: "p", source: "Call Logs"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :mmssms}, %{process_hash: "p", source: :sms_db}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :adb}, %{process_hash: "p", source: "Android Debug Bridge"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :cellebrite}, %{process_hash: "p", source: "Physical Analyzer"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :apple_file_connection}, %{process_hash: "p", source: :afc}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :android_backup}, %{process_hash: "p", source: :mmssms}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :adb}, %{process_hash: "p", source: :sqlite}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :encrypted_backup}, %{process_hash: "p", source: "Manifest.db"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :backup_password}, %{process_hash: "p", source: :ios_backup}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :apk}, %{process_hash: "p", source: "classes.dex"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :android_manifest}, %{process_hash: "p", source: :jadx}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :ipa}, %{process_hash: "p", source: "App Bundle"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :encrypted_backup}, %{process_hash: "p", source: :apk}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :apk}, %{process_hash: "p", source: :sqlite}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :viber}, %{process_hash: "p", source: "ZViberMessage"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :snapchat_db}, %{process_hash: "p", source: :mmssms}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :whatsapp}, %{process_hash: "p", source: "msgstore.db"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :location_db}, %{process_hash: "p", source: "GPS Coordinates"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :geolocation}, %{process_hash: "p", source: :cell_location}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :private_browsing}, %{process_hash: "p", source: :browser_history}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :viber}, %{process_hash: "p", source: :location_db}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :snapchat}, %{process_hash: "p", source: :apk}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :facebook_db}, %{process_hash: "p", source: :mmssms}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :messenger}, %{process_hash: "p", source: :whatsapp}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "iLEAPP"}, %{process_hash: "p", source: :physical_analyzer}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :apollo}, %{process_hash: "p", source: :axiom}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "USERDATA"}, %{process_hash: "p", source: :physical_acquisition}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :application_database}, %{process_hash: "p", source: :sqlite}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :facebook}, %{process_hash: "p", source: :ileapp}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :app_db}, %{process_hash: "p", source: :apk}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "ZMESSAGE"}, %{process_hash: "p", source: :mmssms}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: "ZATTACHMENT"}, %{process_hash: "p", source: :zmessage}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :chrome_history}, %{process_hash: "p", source: "Chrome Cache"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :procmon}, %{process_hash: "p", source: "Process Monitor"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :inetsim}, %{process_hash: "p", source: :remnux}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :dynamic_analysis}, %{process_hash: "p", source: :behavioral_analysis}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :zmessage}, %{process_hash: "p", source: :chrome_history}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :procmon}, %{process_hash: "p", source: :peinfo}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :ida_pro}, %{process_hash: "p", source: :peinfo}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :ghidra}, %{process_hash: "p", source: "Disassembly"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :decompiler}, %{process_hash: "p", source: :control_flow_graph}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :windbg}, %{process_hash: "p", source: :procmon}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :x64dbg}, %{process_hash: "p", source: :breakpoint}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :fiddler}, %{process_hash: "p", source: :squid}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :burp_suite}, %{process_hash: "p", source: "HTTP Proxy"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :ida}, %{process_hash: "p", source: :windbg}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :fiddler}, %{process_hash: "p", source: :procmon}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :javascript}, %{process_hash: "p", source: "SpiderMonkey"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :vbscript}, %{process_hash: "p", source: "Script Deobfuscation"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :oledump}, %{process_hash: "p", source: "vbaProject.bin"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :olevba}, %{process_hash: "p", source: "Embedded Object"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :shellcode}, %{process_hash: "p", source: :scdbg}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :upx}, %{process_hash: "p", source: "Bytehist"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :packed_file}, %{process_hash: "p", source: :peinfo}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :unpacking}, %{process_hash: "p", source: :x64dbg}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :javascript}, %{process_hash: "p", source: :oledump}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :shellcode}, %{process_hash: "p", source: :procmon}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :upx}, %{process_hash: "p", source: :unpacking}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :virtualallocex}, %{process_hash: "p", source: "WriteProcessMemory"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :createremotethread}, %{process_hash: "p", source: :x64dbg}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :process_injection}, %{process_hash: "p", source: :procmon}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :isdebuggerpresent}, %{process_hash: "p", source: "NtQueryInformationProcess"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :floss}, %{process_hash: "p", source: :ida}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :anti_debug}, %{process_hash: "p", source: :peinfo}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :powershell}, %{process_hash: "p", source: "Script Deobfuscation"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :virtualalloc}, %{process_hash: "p", source: :floss}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :powershell}, %{process_hash: "p", source: :procmon}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :virtualprotect}, %{process_hash: "p", source: "VirtualProtectEx"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :process_explorer}, %{process_hash: "p", source: :procmon}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :hardware_breakpoint}, %{process_hash: "p", source: :x64dbg}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :exception_handler}, %{process_hash: "p", source: :seh}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :injected_process}, %{process_hash: "p", source: :dll_injection}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :process_hollowing}, %{process_hash: "p", source: :memory_region}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :virtualprotect}, %{process_hash: "p", source: :wireshark}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :process_explorer}, %{process_hash: "p", source: :ida}]) == []
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :rtfdump}, %{process_hash: "p", source: :oledump}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :oleid}, %{process_hash: "p", source: "OLE Package"}]) == ["p"]
    assert CrossCheck.blind_spots([%{process_hash: "p", source: :rtf_document}, %{process_hash: "p", source: :procmon}]) == []
    assert PhaseScore.score(:lateral, true) == 10
  end
end
