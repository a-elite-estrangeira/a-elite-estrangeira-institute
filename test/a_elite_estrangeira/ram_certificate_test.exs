defmodule AEliteEstrangeira.RamCertificateTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.RamCertificate

  test "generate returns DER certificate and RSA key" do
    {certificate, {:RSAPrivateKey, key}} = RamCertificate.generate()
    assert is_binary(certificate) and byte_size(certificate) > 100
    assert is_binary(key) and byte_size(key) > 100
  end
end
