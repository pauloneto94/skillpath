defmodule Skillpath.LLM.Fake do
  @moduledoc """
  Test adapter. Answers with the `:respond` function given in the
  options, or in `config :skillpath, Skillpath.LLM.Fake, respond: ...`.
  Without one it behaves as if no API key were set.
  """

  @behaviour Skillpath.LLM

  @impl true
  def complete(request, opts) do
    respond =
      Keyword.get_lazy(opts, :respond, fn ->
        :skillpath |> Application.get_env(__MODULE__, []) |> Keyword.get(:respond)
      end)

    if respond, do: respond.(request), else: {:error, :not_configured}
  end
end
