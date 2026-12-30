defmodule QuizProjectWeb.Api.Serializer do
  @moduledoc false

  def quiz(quiz) do
    %{
      id: quiz.id,
      public_slug: quiz.public_slug,
      active: quiz.active,
      inserted_at: datetime(quiz.inserted_at),
      updated_at: datetime(quiz.updated_at),
      versions: Enum.map(quiz.versions, &version_summary/1)
    }
  end

  def version(version) do
    %{
      id: version.id,
      quiz_id: version.quiz_id,
      version_number: version.version_number,
      name: version.name,
      description: version.description,
      total_points: decimal(version.total_points),
      unequal_weights: version.unequal_weights,
      question_order_mode: to_string(version.question_order_mode),
      status: to_string(version.status),
      published_at: datetime(version.published_at),
      changelog: version.changelog,
      inserted_at: datetime(version.inserted_at),
      updated_at: datetime(version.updated_at),
      questions: Enum.map(version.questions, &question/1)
    }
  end

  def question(question) do
    %{
      id: question.id,
      identity_key: question.identity_key,
      position: question.position,
      statement: question.statement,
      type: to_string(question.type),
      allow_partial_credit: question.allow_partial_credit,
      true_false_answer: question.true_false_answer,
      editor_note: question.editor_note,
      weight: decimal(question.weight),
      annulled: question.annulled,
      annulled_reason: question.annulled_reason,
      options: Enum.map(question.options, &option/1)
    }
  end

  def option(option) do
    %{
      id: option.id,
      identity_key: option.identity_key,
      position: option.position,
      text: option.text,
      correct: option.correct
    }
  end

  def product(product) do
    %{
      id: product.id,
      name: product.name,
      description: product.description,
      price: product.price,
      link_url: product.link_url,
      link_text: product.link_text,
      inserted_at: datetime(product.inserted_at),
      updated_at: datetime(product.updated_at)
    }
  end

  # Mesmas chaves que o app envia em `/api/health/ingest`.
  def health_record(record) do
    %{
      id: record.id,
      type: record.type,
      uid: record.uid,
      start: datetime(record.start_at),
      end: datetime(record.end_at),
      offset: record.offset,
      data: record.data
    }
  end

  # Os derivados vêm calculados: o que a balança não envia é estimado aqui.
  def body_measurement(measurement) do
    alias QuizProject.BodyMetrics.{Analysis, Measurement, Series}

    derived =
      Map.new(
        ~w(fat_mass muscle_mass subcutaneous_fat subcutaneous_mass)a,
        fn key ->
          value = Series.value(measurement, key)
          {key, value && Float.round(value / 1, 2)}
        end
      )

    measurement
    |> Map.take(Measurement.metrics())
    |> Map.merge(derived)
    |> Map.merge(%{
      id: measurement.id,
      measured_at: datetime(measurement.measured_at),
      date: Analysis.local_date(measurement),
      source: measurement.source,
      subcutaneous_estimated: Series.estimated_subcutaneous?(measurement)
    })
  end

  def plan(plan) do
    alias QuizProject.Plans.Tree

    %{
      id: plan.id,
      name: plan.name,
      description: plan.description,
      template: plan.template,
      archived: not is_nil(plan.archived_at),
      timer_count: Tree.timer_count(plan.tree),
      step_count: Tree.step_count(plan.tree),
      duration_ms: Tree.duration_ms(plan.tree),
      inserted_at: datetime(plan.inserted_at),
      updated_at: datetime(plan.updated_at)
    }
  end

  def option_attrs(option) do
    %{id: option.id, position: option.position, text: option.text, correct: option.correct}
  end

  defp version_summary(version) do
    %{
      id: version.id,
      version_number: version.version_number,
      name: version.name,
      status: to_string(version.status),
      published_at: datetime(version.published_at),
      updated_at: datetime(version.updated_at)
    }
  end

  defp decimal(nil), do: nil
  defp decimal(%Decimal{} = value), do: Decimal.to_string(value, :normal)
  defp datetime(nil), do: nil
  defp datetime(value), do: DateTime.to_iso8601(value)
end
