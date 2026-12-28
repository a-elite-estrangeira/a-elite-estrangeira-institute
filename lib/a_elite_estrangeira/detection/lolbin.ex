defmodule AEliteEstrangeira.Detection.Lolbin do
  @moduledoc false

  @expected %{
    "wsmprovhost.exe" => ["svchost.exe"],
    "powershell.exe" => ["explorer.exe", "cmd.exe"]
  }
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
