defmodule Lanternhall.Platform.Vault do
  @moduledoc false

  @cipher :aes_256_gcm
  @nonce_bytes 12
  @tag_bytes 16

  @spec encrypt(binary(), String.t()) :: binary()
  def encrypt(value, name) when is_binary(value) and is_binary(name) do
    nonce = :crypto.strong_rand_bytes(@nonce_bytes)

    {encrypted, tag} =
      :crypto.crypto_one_time_aead(@cipher, key(), nonce, value, name, @tag_bytes, true)

    nonce <> tag <> encrypted
  end

  @spec decrypt(binary(), String.t()) :: {:ok, binary()} | :error
  def decrypt(
        <<nonce::binary-size(@nonce_bytes), tag::binary-size(@tag_bytes), encrypted::binary>>,
        name
      )
      when is_binary(name) do
    case :crypto.crypto_one_time_aead(@cipher, key(), nonce, encrypted, name, tag, false) do
      :error -> :error
      value -> {:ok, value}
    end
  end

  def decrypt(too_short, name) when is_binary(too_short) and is_binary(name), do: :error

  defp key do
    :lanternhall
    |> Application.fetch_env!(__MODULE__)
    |> Keyword.fetch!(:key)
  end
end
