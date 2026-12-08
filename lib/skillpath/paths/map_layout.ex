defmodule Skillpath.Paths.MapLayout do
  @moduledoc """
  Lays out a learning path as a metro line: stations in rows that wind
  back and forth (left to right, then right to left), joined by track,
  with the goal as the last stop. Pure geometry, for an SVG viewBox; the
  page decides colours and labels.

      ●───●───●───●╮
      ╭●───●───●───●╯
      ╰●───⚑

  Each piece of track takes the status of the station it leads to, so
  the line is "done" up to the last finished step and "active" into the
  next one.
  """

  @gap_x 150
  @gap_y 120
  @pad_x 70
  @pad_y 50

  @type status :: :done | :active | :pending
  @type station :: %{
          step: struct() | map() | nil,
          index: non_neg_integer(),
          x: number(),
          y: number(),
          status: status() | :goal
        }
  @type track :: %{d: String.t(), status: status() | :goal}
  @type t :: %{
          width: number(),
          height: number(),
          stations: [station()],
          tracks: [track()]
        }

  @doc """
  Lays out `steps` (each with a `:status`), in order, `per_row` to a row,
  plus a goal station at the end. `per_row` must be at least 1.
  """
  @spec layout([map()], pos_integer()) :: t()
  def layout(steps, per_row) when is_integer(per_row) and per_row >= 1 do
    stations =
      steps
      |> Enum.map(&%{step: &1, status: station_status(&1)})
      |> Kernel.++([%{step: nil, status: :goal}])
      |> Enum.with_index()
      |> Enum.map(fn {station, index} ->
        {x, y} = position(index, per_row)
        Map.merge(station, %{index: index, x: x, y: y})
      end)

    tracks =
      stations
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map(fn [from, to] -> %{d: track(from, to), status: to.status} end)

    columns = min(length(stations), per_row)
    rows = div(length(stations) - 1, per_row) + 1

    %{
      width: 2 * @pad_x + (columns - 1) * @gap_x,
      height: 2 * @pad_y + (rows - 1) * @gap_y,
      stations: stations,
      tracks: tracks
    }
  end

  defp station_status(%{status: status}) when status in [:done, :active], do: status
  defp station_status(_step), do: :pending

  # Even rows run left to right, odd rows right to left.
  defp position(index, per_row) do
    row = div(index, per_row)
    col = rem(index, per_row)
    col = if rem(row, 2) == 0, do: col, else: per_row - 1 - col
    {@pad_x + col * @gap_x, @pad_y + row * @gap_y}
  end

  # On the same row: a straight line. Down to the next row: a bend that
  # bulges out past the edge of the line, the way a metro map turns.
  defp track(%{y: y} = from, %{y: y} = to), do: "M #{from.x} #{y} L #{to.x} #{y}"

  defp track(from, to) do
    bulge = if from.x > @pad_x, do: from.x + @gap_x / 2, else: from.x - @gap_x / 2
    "M #{from.x} #{from.y} C #{bulge} #{from.y}, #{bulge} #{to.y}, #{to.x} #{to.y}"
  end
end
