defmodule QuizProject.BodyMetricsTest do
  use QuizProject.DataCase, async: true

  alias QuizProject.BodyMetrics
  alias QuizProject.BodyMetrics.Csv
  alias QuizProject.BodyMetrics.Series

  @header "DATE,TIME,SOURCE,WEIGHT,BODY_FAT,COMMENT\n"

  describe "Csv.parse/1" do
    test "converte Brasília para UTC, virando o dia quando preciso" do
      assert {:ok, %{measurements: [m]}} =
               Csv.parse(@header <> "2026-12-26,22:30:45,x,72.8,31,\n")

      assert m.measured_at == ~U[2026-12-27 01:30:00Z]
    end

    test "no mesmo minuto fica a linha mais completa" do
      csv = @header <> "2026-06-25,09:41:00,x,71.6,,\n2026-06-25,09:41:30,x,71.6,32.8,\n"
      assert {:ok, %{measurements: [%{body_fat: 32.8}], merged: 1}} = Csv.parse(csv)
    end

    test "pesagem só com peso e IMC fica de fora" do
      csv = "DATE,TIME,WEIGHT,BMI,BODY_FAT\n2026-01-02,08:00,70,29,\n2026-01-03,08:00,70,29,30\n"

      assert {:ok, %{measurements: [%{body_fat: 30.0}], weight_only: 1, merged: 0}} =
               Csv.parse(csv)
    end

    test "aceita dateTime, aspas com vírgula e quebra de linha e CRLF" do
      csv =
        "\uFEFF\"dateTime\",\"weight\",\"water\",\"comment\"\r\n\"2026-01-02 08:00\",\"70\",\"50\",\"a,\nb\"\r\n"

      assert {:ok, %{measurements: [%{weight: 70.0, source: "CSV"}]}} = Csv.parse(csv)
    end

    test "recusa arquivo vazio, binário, sem colunas ou com valor inválido" do
      assert {:error, "O arquivo está vazio."} = Csv.parse("")
      assert {:error, "O arquivo não é" <> _} = Csv.parse(<<0xD0, 0xCF, 0x11, 0xE0>>)
      assert {:error, "Falta a coluna WEIGHT."} = Csv.parse("DATE,TIME\n")
      assert {:error, "Faltam as colunas" <> _} = Csv.parse("WEIGHT\n70\n")
      assert {:error, "Linha 2: valor inválido em WEIGHT."} = Csv.parse(row("70kg"))
      assert {:error, "Linha 2: sem peso."} = Csv.parse(row(""))
      assert {:error, "Linha 2: data ou hora inválida."} = Csv.parse(@header <> "x,y,z,70,,\n")
    end
  end

  describe "importação" do
    setup do
      %{user: register!()}
    end

    test "não duplica o que já foi importado", %{user: user} do
      assert {:ok, preview} = BodyMetrics.preview_import(user, row("70"))
      assert {:ok, 1} = BodyMetrics.import_measurements(user, preview)

      assert {:ok, %{new: [], existing: 1}} = BodyMetrics.preview_import(user, row("71"))
      assert [%{weight: 70.0}] = BodyMetrics.list_measurements(user)
    end
  end

  describe "Series" do
    defp at(day), do: %{measured_at: DateTime.add(~U[2026-01-01 00:00:00Z], day, :day)}

    test "pausas longas viram vãos, e muitas pausas não estouram a largura" do
      points = Enum.map([0, 1, 31], &{at(&1), 5.0})
      %{holes: [hole]} = axis = Series.layout(Enum.map(points, &elem(&1, 0)))
      scale = Series.scale([5.0], 3, 1)

      assert_in_delta hole.to - hole.from, 6, 0.01
      assert Series.bridge_path(points, axis, scale) =~ ~r/^M[\d.]+ [\d.]+L[\d.]+ [\d.]+$/

      %{segments: segments} = Series.layout(Enum.map(0..59, &at(&1 * 20)))
      assert Enum.all?(segments, &(&1.width > 0))
      assert_in_delta List.last(segments).x + List.last(segments).width, 1000, 0.01
    end

    test "leitura isolada vira ponto, sem traço de linha" do
      points = Enum.map([0, 30, 31], &{at(&1), 5.0})
      axis = Series.layout(Enum.map(points, &elem(&1, 0)))
      scale = Series.scale([5.0], 3, 1)

      assert Series.dots_path(points, axis, scale) =~ ~r/^M[\d.]+ [\d.]+h0.01$/
      assert Series.line_path(points, axis, scale) =~ ~r/^M[\d.]+ [\d.]+L[\d.]+ [\d.]+$/
    end

    test "a média de 7 dias usa medições anteriores ao intervalo visível" do
      [old, new] = all = [Map.put(at(0), :v, 10), Map.put(at(3), :v, 20)]
      assert [{^new, 15.0}] = Series.points([new], all, & &1.v, true)
      assert [{^old, 10}] = Series.points([old], all, & &1.v, false)
    end

    test "gordura subcutânea é estimada só quando não veio, em % e kg" do
      m = %{weight: 70.0, body_fat: 30.0, subcutaneous_fat: nil}
      assert_in_delta Series.value(m, :subcutaneous_fat), 21.39, 0.001
      assert_in_delta Series.value(m, :subcutaneous_mass), 14.973, 0.001
      assert Series.estimated_subcutaneous?(m)

      measured = %{m | subcutaneous_fat: 20.0}
      assert Series.value(measured, :subcutaneous_mass) == 14.0
      refute Series.estimated_subcutaneous?(measured)

      refute Series.value(%{m | body_fat: nil}, :subcutaneous_mass)
    end

    test "escala de um valor só ainda tem altura" do
      %{low: low, high: high} = Series.scale([7.0, 7.0], 3, 1)
      assert low < 7 and high > 7
    end
  end

  defp register! do
    {:ok, user} =
      QuizProject.Accounts.register_user(
        %{email: "saude#{System.unique_integer([:positive])}@teste.com", password: "senha12345"},
        authorize?: false
      )

    user
  end

  defp row(weight), do: @header <> "2026-01-02,08:00:00,x,#{weight},30,\n"
end
