defmodule QuizProjectWeb.GzipBodyReader do
  @moduledoc """
  `body_reader` do `Plug.Parsers`: descomprime corpos com
  `Content-Encoding: gzip` em `/api/health/ingest`, a única rota que os recebe.

  A leitura acontece antes da autenticação, por isso há teto para o corpo
  comprimido e para o resultado, contra bombas de descompressão.
  """

  @max_compressed 5_000_000
  @max_inflated 20_000_000

  def read_body(conn, opts) do
    if conn.path_info == ["api", "health", "ingest"] and
         Plug.Conn.get_req_header(conn, "content-encoding") == ["gzip"] do
      read_gzip(conn, Keyword.put(opts, :length, @max_compressed))
    else
      Plug.Conn.read_body(conn, opts)
    end
  end

  defp read_gzip(conn, opts) do
    with {:ok, compressed, conn} <- Plug.Conn.read_body(conn, opts),
         {:ok, body} <- inflate(compressed) do
      {:ok, body, conn}
    else
      # `{:more, ...}` é como o parser entende "grande demais" (413).
      {:more, _partial, conn} -> {:more, "", conn}
      :too_large -> {:more, "", conn}
      {:error, reason} -> {:error, reason}
    end
  end

  defp inflate(compressed) do
    zstream = :zlib.open()

    try do
      # 16 + 15: cabeçalho gzip com a janela máxima.
      :ok = :zlib.inflateInit(zstream, 31)
      inflate_chunks(zstream, :zlib.safeInflate(zstream, compressed), [], 0)
    rescue
      ErlangError -> {:error, :invalid_gzip}
    after
      :zlib.close(zstream)
    end
  end

  defp inflate_chunks(zstream, {status, output}, chunks, size) do
    size = size + IO.iodata_length(output)

    cond do
      size > @max_inflated ->
        :too_large

      status == :continue ->
        inflate_chunks(zstream, :zlib.safeInflate(zstream, []), [chunks, output], size)

      true ->
        # Levanta se o gzip veio truncado.
        :ok = :zlib.inflateEnd(zstream)
        {:ok, IO.iodata_to_binary([chunks, output])}
    end
  end
end
