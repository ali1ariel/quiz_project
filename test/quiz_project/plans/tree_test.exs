defmodule QuizProject.Plans.TreeTest do
  use ExUnit.Case, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Plans.Duration
  alias QuizProject.Plans.Tree

  test "totais do exemplo HIIT: (40s + 20s) * 5 + 2min = 7min, 11 etapas" do
    nodes = hiit_tree()

    assert Tree.duration_ms(nodes) == 420_000
    assert Tree.step_count(nodes) == 11
    assert Tree.timer_count(nodes) == 3
    assert Tree.block_count(nodes) == 2
  end

  test "Série e Tabata repetem do mesmo jeito: ×5 em qualquer bloco multiplica igual" do
    nodes = Tree.bump_repeat(hiit_tree(), "tabata", 4)

    assert Tree.find(nodes, "tabata")["repeat"] == 5
    assert Tree.duration_ms(nodes) == 60_000 * 5 * 5 + 120_000
  end

  test "repetição fica entre 1 e o máximo" do
    nodes = Tree.bump_repeat(hiit_tree(), "tabata", -10)
    assert Tree.find(nodes, "tabata")["repeat"] == 1

    nodes = Tree.bump_repeat(nodes, "tabata", 500)
    assert Tree.find(nodes, "tabata")["repeat"] == Tree.max_repeat()
  end

  test "envolver um cronômetro em bloco herda nome e cor e começa em ×1" do
    nodes = Tree.wrap(hiit_tree(), "pausa")
    block = Enum.find(Tree.find(nodes, "tabata")["children"], &(&1["kind"] == "block"))

    assert block["name"] == "Pausa"
    assert block["color"] == "green"
    assert block["repeat"] == 1
    assert [%{"id" => "pausa"}] = block["children"]

    nodes = Tree.put_field(nodes, block["id"], "repeat", 3)
    assert Tree.duration_ms(nodes) == (40_000 + 3 * 20_000) * 5 + 120_000
  end

  test "desfazer bloco devolve os filhos ao nível de cima" do
    nodes = Tree.unwrap(hiit_tree(), "tabata")

    serie = Tree.find(nodes, "serie")
    assert Enum.map(serie["children"], & &1["id"]) == ["foco", "pausa"]
    assert Tree.find(nodes, "tabata") == nil
  end

  test "mover troca de posição só dentro do mesmo nível e para nas pontas" do
    nodes = Tree.move(hiit_tree(), "pausa", :up)
    assert Enum.map(Tree.find(nodes, "tabata")["children"], & &1["id"]) == ["pausa", "foco"]

    assert Tree.move(nodes, "pausa", :up) == nodes
    assert Enum.map(Tree.move(hiit_tree(), "descanso", :up), & &1["id"]) == ["descanso", "serie"]
  end

  test "duplicar gera ids novos em todo o ramo" do
    nodes = Tree.duplicate(hiit_tree(), "serie")

    assert [serie, copy, _descanso] = nodes
    assert copy["name"] == serie["name"]
    refute copy["id"] == serie["id"]
    refute hd(copy["children"])["id"] == hd(serie["children"])["id"]
  end

  test "remover tira o nó e seus filhos" do
    nodes = Tree.remove(hiit_tree(), "tabata")
    assert Tree.step_count(nodes) == 1
  end

  describe "validate/1" do
    test "aceita a árvore do exemplo" do
      assert Tree.validate(hiit_tree()) == :ok
      assert Tree.validate_for_save(hiit_tree()) == :ok
    end

    test "countup é bloqueado" do
      nodes = Tree.put_field(hiit_tree(), "foco", "mode", "countup")
      assert Tree.validate(nodes) == {:error, :countup_not_allowed}
    end

    test "duração fora de 1s..24h é recusada" do
      assert Tree.validate(Tree.put_field(hiit_tree(), "foco", "duration_ms", 0)) ==
               {:error, :invalid_duration}

      assert Tree.validate(Tree.put_field(hiit_tree(), "foco", "duration_ms", 25 * 3_600_000)) ==
               {:error, :invalid_duration}
    end

    test "cor fora da paleta e repetição fora da faixa são recusadas" do
      assert Tree.validate(Tree.put_field(hiit_tree(), "foco", "color", "pink")) ==
               {:error, :invalid_color}

      assert Tree.validate(Tree.put_field(hiit_tree(), "serie", "repeat", 0)) ==
               {:error, :invalid_repeat}
    end

    test "limita etapas e profundidade" do
      many = Tree.put_field(hiit_tree(), "serie", "repeat", 99)
      many = Tree.put_field(many, "tabata", "repeat", 99)
      assert Tree.validate(many) == {:error, :too_many_steps}

      deep =
        Enum.reduce(1..6, [Tree.new_timer()], fn _, acc ->
          [Tree.new_block(%{"children" => acc})]
        end)

      assert Tree.validate(deep) == {:error, :too_deep}
    end

    test "salvar exige cronômetro, nomes e blocos preenchidos" do
      assert Tree.validate_for_save([]) == {:error, :no_timers}

      empty_block = hiit_tree() ++ [Tree.new_block()]
      assert Tree.validate_for_save(empty_block) == {:error, :empty_block}

      assert Tree.validate_for_save(Tree.put_field(hiit_tree(), "foco", "name", "  ")) ==
               {:error, :blank_name}
    end
  end

  test "sanitize apara textos e troca vazio por nil" do
    nodes = Tree.put_field(hiit_tree(), "foco", "description", "   ")
    nodes = Tree.put_field(nodes, "foco", "name", "  Foco  ")

    foco = nodes |> Tree.sanitize() |> Tree.find("foco")
    assert foco["name"] == "Foco"
    assert foco["description"] == nil
  end

  test "som do item: validado e, ao sanitizar, descartado se desconhecido" do
    ok = Tree.put_field(hiit_tree(), "foco", "sound", "bell")
    assert Tree.validate(ok) == :ok
    assert Tree.find(Tree.sanitize(ok), "foco")["sound"] == "bell"

    ruim = Tree.put_field(hiit_tree(), "foco", "sound", "inexistente")
    assert Tree.validate(ruim) == {:error, :invalid_sound}
    refute Map.has_key?(Tree.find(Tree.sanitize(ruim), "foco"), "sound")

    # "Sem som" é uma escolha explícita e precisa sobreviver ao salvar.
    mudo = Tree.put_field(hiit_tree(), "foco", "sound", "none")
    assert Tree.validate(mudo) == :ok
    assert Tree.find(Tree.sanitize(mudo), "foco")["sound"] == "none"

    # nil (voltou ao padrão) é válido e some ao salvar.
    padrao = Tree.put_field(hiit_tree(), "serie", "sound", nil)
    assert Tree.validate(padrao) == :ok
    refute Map.has_key?(Tree.find(Tree.sanitize(padrao), "serie"), "sound")
  end

  test "mudo da contagem: só `true` é guardado; false e nil somem ao salvar" do
    mudo = Tree.put_field(hiit_tree(), "foco", "mute_countdown", true)
    assert Tree.validate(mudo) == :ok
    assert Tree.find(Tree.sanitize(mudo), "foco")["mute_countdown"] == true

    for valor <- [false, nil] do
      tree = Tree.put_field(hiit_tree(), "foco", "mute_countdown", valor)
      assert Tree.validate(tree) == :ok
      refute Map.has_key?(Tree.find(Tree.sanitize(tree), "foco"), "mute_countdown")
    end

    assert Tree.validate(Tree.put_field(hiit_tree(), "foco", "mute_countdown", "sim")) ==
             {:error, :invalid_tree}
  end

  test "pausa ao terminar: só `true` é guardado; false e nil somem ao salvar" do
    pausa = Tree.put_field(hiit_tree(), "foco", "pause_at_end", true)
    assert Tree.validate(pausa) == :ok
    assert Tree.find(Tree.sanitize(pausa), "foco")["pause_at_end"] == true

    for valor <- [false, nil] do
      tree = Tree.put_field(hiit_tree(), "foco", "pause_at_end", valor)
      assert Tree.validate(tree) == :ok
      refute Map.has_key?(Tree.find(Tree.sanitize(tree), "foco"), "pause_at_end")
    end

    assert Tree.validate(Tree.put_field(hiit_tree(), "foco", "pause_at_end", "sim")) ==
             {:error, :invalid_tree}
  end

  describe "Duration" do
    test "interpreta segundos, m:ss e h:mm:ss" do
      assert Duration.parse("40") == {:ok, 40_000}
      assert Duration.parse("1:30") == {:ok, 90_000}
      assert Duration.parse(" 1:05:00 ") == {:ok, 3_900_000}
    end

    test "só dígitos preenchem da direita para a esquerda" do
      assert Duration.parse("30") == {:ok, 30_000}
      assert Duration.parse("100") == {:ok, 60_000}
      assert Duration.parse("230") == {:ok, 150_000}
      assert Duration.parse("90") == {:ok, 90_000}
      assert Duration.parse("10000") == {:ok, 3_600_000}
    end

    test "recusa lixo" do
      for bad <- ["", "abc", "1:2:3:4", "-5", "1.5"] do
        assert Duration.parse(bad) == :error
      end
    end

    test "formata" do
      assert Duration.clock(40_000) == "00:40"
      assert Duration.clock(3_900_000) == "1:05:00"
      assert Duration.short(420_000) == "7:00"
    end
  end
end
