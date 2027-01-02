defmodule Lanternhall.Platform.VaultTest do
  use ExUnit.Case, async: false

  alias Lanternhall.Platform.Vault

  @encrypted_by_node Base.decode16!(
                       "000102030405060708090a0b" <>
                         "d97ca2b1d158abe52d8d77f7bc6a99aa" <>
                         "6536fe2bafa7699d386fc850304e9f0e2693359317d1ea9db3",
                       case: :lower
                     )

  test "decrypts what it encrypted" do
    for value <- ["", "s3cr3t", "clé à garder", :crypto.strong_rand_bytes(10_000)] do
      assert value |> Vault.encrypt("fixture_feed") |> Vault.decrypt("fixture_feed") ==
               {:ok, value}
    end
  end

  test "decrypts a value that Node encrypted with AES-256-GCM: nonce, tag, encrypted value" do
    assert Vault.decrypt(@encrypted_by_node, "fixture_feed") == {:ok, "https://example.com/a.ics"}
  end

  test "takes 12 new random bytes as the nonce each time it encrypts, whatever the seed of :rand" do
    nonces =
      for _ <- 1..1_000 do
        :rand.seed(:exsss, {1, 2, 3})
        binary_part(Vault.encrypt("s3cr3t", "fixture_feed"), 0, 12)
      end

    assert Enum.uniq(nonces) == nonces

    for position <- 0..11 do
      assert nonces |> Enum.uniq_by(&:binary.at(&1, position)) |> length() > 100
    end
  end

  test "does not decrypt a value under another name" do
    assert Vault.decrypt(@encrypted_by_node, "fixture_other") == :error
  end

  test "does not decrypt a value with another key" do
    previous = Application.fetch_env!(:lanternhall, Vault)
    on_exit(fn -> Application.put_env(:lanternhall, Vault, previous) end)
    Application.put_env(:lanternhall, Vault, key: String.duplicate("another!", 4))

    assert Vault.decrypt(@encrypted_by_node, "fixture_feed") == :error
  end

  test "does not decrypt a value with any one byte changed" do
    for position <- 0..(byte_size(@encrypted_by_node) - 1) do
      <<before::binary-size(^position), byte, rest::binary>> = @encrypted_by_node
      changed = <<before::binary, Bitwise.bxor(byte, 1), rest::binary>>

      assert Vault.decrypt(changed, "fixture_feed") == :error
    end
  end

  test "does not decrypt a value that is cut short" do
    for size <- 0..(byte_size(@encrypted_by_node) - 1) do
      assert Vault.decrypt(binary_part(@encrypted_by_node, 0, size), "fixture_feed") == :error
    end
  end

  test "refuses a missing value before :crypto gets it, whose error shows the key" do
    assert_raise FunctionClauseError, ~r/Vault\.encrypt\/2/, fn ->
      Vault.encrypt(Process.get(:missing_value), "fixture_feed")
    end
  end
end
