defmodule AEliteEstrangeira.ProbeEvidencePacketTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.{Evidence, Packet, Probe, Toolkit}

  test "evidence stamp and verify" do
    evidence = Evidence.stamp("test", "abc")
    assert evidence.bytes == 3
    assert {:ok, true} = Evidence.verify(evidence, "abc")
    assert {:ok, false} = Evidence.verify(evidence, "abd")
    assert {:error, :invalid_evidence} = Evidence.verify(%{}, "abc")
  end

  test "evidence custody chain detects gaps and tampering" do
    evidence =
      Evidence.stamp("test", "abc")
      |> Evidence.transfer("collector", "vault")
      |> Evidence.transfer("vault", "analyst")

    assert Evidence.custody_valid?(evidence)
    refute Evidence.custody_valid?(Evidence.stamp("test", "abc"))

    [first, second] = evidence.custody
    refute Evidence.custody_valid?(%{evidence | custody: [%{first | to: "other"}, second]})
    refute Evidence.custody_valid?(%{evidence | custody: [second]})
    assert {:error, :invalid_evidence} = Evidence.transfer(evidence, "", "analyst")
  end

  test "ipv4 header parse" do
    packet = <<0x45, 0, 0, 60, 0, 0, 0, 0, 64, 6, 0, 0, 127, 0, 0, 1, 10, 0, 0, 2>>
    assert {:ok, header} = Packet.ipv4_header(packet)
    assert header.version == 4
    assert header.protocol == 6
    assert header.source == "127.0.0.1"
    assert header.destination == "10.0.0.2"
    refute header.checksum_valid

    assert {:ok, %{checksum_valid: true}} =
             Packet.ipv4_header(
               <<0x45, 0, 0, 60, 0, 0, 0, 0, 64, 6, 0xF1, 0xB9, 127, 0, 0, 1, 10, 0, 0, 2>>
             )

    assert {:error, :not_ipv4} = Packet.ipv4_header(<<1, 2, 3>>)

    assert {:error, :not_ipv4} =
             Packet.ipv4_header(
               <<0x65, 0, 0, 60, 0, 0, 0, 0, 64, 6, 0, 0, 127, 0, 0, 1, 10, 0, 0, 2>>
             )

    assert {:error, :not_ipv4} =
             Packet.ipv4_header(
               <<0x44, 0, 0, 60, 0, 0, 0, 0, 64, 6, 0, 0, 127, 0, 0, 1, 10, 0, 0, 2>>
             )

    assert {:error, :not_ipv4} =
             Packet.ipv4_header(
               <<0x46, 0, 0, 60, 0, 0, 0, 0, 64, 6, 0, 0, 127, 0, 0, 1, 10, 0, 0, 2>>
             )

    assert {:error, :not_ipv4} =
             Packet.ipv4_header(
               <<0x45, 0, 0, 10, 0, 0, 0, 0, 64, 6, 0, 0, 127, 0, 0, 1, 10, 0, 0, 2>>
             )
  end

  test "probe closed port" do
    assert {:error, _reason} = Probe.tcp("127.0.0.1", 9, 500)
  end

  test "image kind requires full signature and trailer" do
    png =
      <<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, 13::32, "IHDR", 2::32, 3::32, 8, 2, 0, 0, 0, 0::32,
        0, 0, 0, 0, "IEND", 0xAE, 0x42, 0x60, 0x82>>

    assert {:ok, :png} = Toolkit.image_kind(png)
    assert {:ok, {2, 3}} = Toolkit.png_size(png)
    assert {:error, :unknown} = Toolkit.image_kind(<<0x89, "PNG", "truncated">>)
    assert {:error, :unknown} = Toolkit.image_kind(binary_part(png, 0, byte_size(png) - 1))
    assert {:ok, :jpeg} = Toolkit.image_kind(<<0xFF, 0xD8, 0xFF, 0xE0, 0, 0xFF, 0xD9>>)
    assert {:error, :unknown} = Toolkit.image_kind(<<0xFF, 0xD8, 0x00, 0xFF, 0xD9>>)
    assert {:ok, :gif} = Toolkit.image_kind(<<"GIF89a", 1, 0, 1, 0, 0x3B>>)
    assert {:error, :unknown} = Toolkit.image_kind(<<"GIF89a", 1, 0, 1, 0>>)

    assert {:error, :not_png} =
             Toolkit.png_size(<<0x89, "PNG", 0::64, 13::32, "IHDR", 0::32, 3::32>>)
  end
end
