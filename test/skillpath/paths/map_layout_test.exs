defmodule Skillpath.Paths.MapLayoutTest do
  use ExUnit.Case, async: true

  alias Skillpath.Paths.MapLayout

  defp steps(statuses), do: Enum.with_index(statuses, &%{skill_id: &2 + 1, status: &1})

  test "adds the goal as the last station" do
    %{stations: stations} = MapLayout.layout(steps([:done, :active]), 5)
    assert Enum.map(stations, & &1.status) == [:done, :active, :goal]
    assert List.last(stations).step == nil
  end

  test "winds back and forth, row by row" do
    %{stations: stations} = MapLayout.layout(steps(List.duplicate(:pending, 5)), 3)
    xy = Enum.map(stations, &{&1.x, &1.y})

    # Row 1 left to right, row 2 right to left.
    assert [{a, y1}, {b, y1}, {c, y1}, {c2, y2}, {b2, y2}, {a2, y2}] = xy
    assert a < b and b < c
    assert {a2, b2, c2} == {a, b, c}
    assert y2 > y1
  end

  test "track takes the status of the station it leads to" do
    %{tracks: tracks} = MapLayout.layout(steps([:done, :done, :active, :pending]), 5)
    assert Enum.map(tracks, & &1.status) == [:done, :active, :pending, :goal]
  end

  test "track is straight on a row and bends between rows" do
    %{tracks: [straight, bend | _]} = MapLayout.layout(steps([:done, :done, :done]), 2)
    assert straight.d =~ ~r/^M [\d.]+ [\d.]+ L/
    assert bend.d =~ ~r/^M [\d.]+ [\d.]+ C/
  end

  test "the view box fits every station" do
    for per_row <- 1..6, n <- 0..12 do
      %{width: w, height: h, stations: stations} =
        MapLayout.layout(steps(List.duplicate(:pending, n)), per_row)

      assert Enum.all?(stations, &(&1.x > 0 and &1.x < w and &1.y > 0 and &1.y < h))
    end
  end
end
