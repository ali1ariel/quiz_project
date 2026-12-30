defmodule QuizProject.BodyMetrics.Ingest do
  @moduledoc """
  Aplica um lote do app Quizzes Health: grava `records` e apaga `removed`.

  Um item inválido recusa o lote inteiro: o app só avança o marcador de
  sincronização com 2xx, então aceitar em parte perderia o resto.
  """
  require Ash.Query

  alias QuizProject.BodyMetrics.HealthRecord
  alias QuizProject.Repo

  def run(user, %{"records" => records} = payload) when is_list(records) do
    removed = Map.get(payload, "removed", [])

    with {:ok, attrs} <- parse_all(records, &parse_record/1),
         {:ok, keys} <- parse_all(removed, &parse_key/1) do
      # O Postgres recusa um upsert que toque a mesma linha duas vezes.
      attrs =
        attrs
        |> Enum.reverse()
        |> Enum.uniq_by(&{&1.type, &1.uid})
        |> Enum.map(&Map.put(&1, :user_id, user.id))

      Repo.transaction(fn ->
        upsert(attrs)
        %{accepted: length(attrs), removed: remove(user, keys)}
      end)
    end
  end

  def run(_user, _payload), do: {:error, "records precisa ser uma lista"}

  defp parse_all(items, parse) when is_list(items) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, parsed} ->
      case parse.(item) do
        {:ok, value} -> {:cont, {:ok, [value | parsed]}}
        {:error, message} -> {:halt, {:error, message}}
      end
    end)
    |> case do
      {:ok, parsed} -> {:ok, Enum.reverse(parsed)}
      error -> error
    end
  end

  defp parse_all(_items, _parse), do: {:error, "removed precisa ser uma lista"}

  defp parse_record(%{"data" => data} = item) when is_map(data) do
    with {:ok, {type, uid}} <- parse_key(item),
         {:ok, start_at} <- instant(item["start"]),
         {:ok, end_at} <- optional_instant(item["end"]),
         {:ok, offset} <- offset(item["offset"]) do
      {:ok,
       %{type: type, uid: uid, start_at: start_at, end_at: end_at, offset: offset, data: data}}
    end
  end

  defp parse_record(_item), do: {:error, "cada registro precisa de um objeto data"}

  defp parse_key(%{"type" => type, "uid" => uid}) when is_binary(uid) and uid != "" do
    if type in HealthRecord.types(),
      do: {:ok, {type, uid}},
      else: {:error, "type desconhecido: #{inspect(type)}"}
  end

  defp parse_key(_item), do: {:error, "cada item precisa de type e uid"}

  defp instant(text) when is_binary(text) do
    case DateTime.from_iso8601(text) do
      {:ok, datetime, _offset} -> {:ok, datetime}
      {:error, _reason} -> {:error, "instante inválido: #{inspect(text)}"}
    end
  end

  defp instant(value), do: {:error, "instante inválido: #{inspect(value)}"}

  defp optional_instant(nil), do: {:ok, nil}
  defp optional_instant(value), do: instant(value)

  defp offset(value) when is_nil(value) or is_binary(value), do: {:ok, value}
  defp offset(value), do: {:error, "offset inválido: #{inspect(value)}"}

  defp upsert([]), do: :ok

  defp upsert(attrs) do
    %Ash.BulkResult{status: :success} =
      Ash.bulk_create!(attrs, HealthRecord, :upsert, authorize?: false, return_errors?: true)

    :ok
  end

  defp remove(user, keys) do
    keys
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.reduce(0, fn {type, uids}, total ->
      %Ash.BulkResult{records: deleted} =
        HealthRecord
        |> Ash.Query.filter(user_id == ^user.id and type == ^type and uid in ^uids)
        |> Ash.bulk_destroy!(:destroy, %{},
          authorize?: false,
          strategy: [:atomic, :stream],
          return_records?: true
        )

      total + length(deleted)
    end)
  end
end
