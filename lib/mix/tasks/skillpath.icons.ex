defmodule Mix.Tasks.Skillpath.Icons do
  @shortdoc "Draws the app icons (PNG) into priv/static/icons"

  @moduledoc """
  Draws the install icons for the PWA, so no image tool is needed:

      mix skillpath.icons

  The icon is a path of three nodes (start, step, goal) in white on the
  app's orange. Each pixel's coverage comes from a signed distance
  function, which gives anti-aliased edges in one pass. The PNG is
  written by hand: RGBA rows, zlib, and CRC-checked chunks.

  Files:

    * `icon-192.png`, `icon-512.png` — rounded square, transparent corners
    * `icon-maskable-512.png` — full bleed, drawing inside the safe zone
    * `apple-touch-icon.png` — 180 px, full bleed (iOS rounds it)
  """

  use Mix.Task

  @dir "priv/static/icons"

  @icons [
    {"icon-192.png", 192, :rounded},
    {"icon-512.png", 512, :rounded},
    {"icon-maskable-512.png", 512, :full_bleed},
    {"apple-touch-icon.png", 180, :full_bleed}
  ]

  @orange {0xF9, 0x73, 0x16}
  @white {0xFF, 0xFF, 0xFF}

  # Nodes in unit coordinates (0..1, y down) and their radii; the last
  # node is the goal, so it is the largest.
  @nodes [{{0.28, 0.72}, 0.075}, {{0.50, 0.50}, 0.075}, {{0.72, 0.28}, 0.11}]
  @line_half_width 0.04
  @corner_radius 0.22

  @impl Mix.Task
  def run(_args) do
    File.mkdir_p!(@dir)

    for {name, size, shape} <- @icons do
      path = Path.join(@dir, name)
      File.write!(path, png(size, shape))
      Mix.shell().info("* #{path} (#{size}x#{size})")
    end

    :ok
  end

  @doc "The icon as PNG bytes. `shape` is `:rounded` or `:full_bleed`."
  @spec png(pos_integer(), :rounded | :full_bleed) :: binary()
  def png(size, shape) when shape in [:rounded, :full_bleed] do
    rows =
      for y <- 0..(size - 1), into: <<>> do
        row = for x <- 0..(size - 1), into: <<>>, do: pixel(x, y, size, shape)
        # Filter type 0 (none) before each row.
        <<0, row::binary>>
      end

    encode(size, size, rows)
  end

  defp pixel(x, y, size, shape) do
    px = 1 / size
    point = {(x + 0.5) * px, (y + 0.5) * px}

    alpha =
      case shape do
        :rounded -> coverage(rounded_square(point), px)
        :full_bleed -> 1.0
      end

    # The maskable icon may be cropped to a circle of radius 0.4, so its
    # drawing shrinks to stay inside that safe zone.
    scale = if shape == :full_bleed, do: 0.8, else: 1.0
    glyph = coverage(glyph(unscale(point, scale)) * scale, px)

    {r, g, b} = mix(@orange, @white, glyph)
    <<r, g, b, round(alpha * 255)>>
  end

  defp unscale({u, v}, scale), do: {0.5 + (u - 0.5) / scale, 0.5 + (v - 0.5) / scale}

  # Signed distance to the path drawing: negative inside.
  defp glyph(point) do
    centers = Enum.map(@nodes, &elem(&1, 0))

    lines =
      centers
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map(fn [a, b] -> segment(point, a, b) - @line_half_width end)

    circles = Enum.map(@nodes, fn {center, radius} -> distance(point, center) - radius end)

    Enum.min(lines ++ circles)
  end

  defp rounded_square({u, v}) do
    half = 0.5 - @corner_radius
    qx = abs(u - 0.5) - half
    qy = abs(v - 0.5) - half
    outside = :math.sqrt(:math.pow(max(qx, 0), 2) + :math.pow(max(qy, 0), 2))
    outside + min(max(qx, qy), 0) - @corner_radius
  end

  # Distance from p to the segment a-b: project onto the line, clamp to
  # the ends.
  defp segment({px, py} = p, {ax, ay}, {bx, by}) do
    {dx, dy} = {bx - ax, by - ay}
    t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)
    t = t |> max(0.0) |> min(1.0)
    distance(p, {ax + t * dx, ay + t * dy})
  end

  defp distance({x1, y1}, {x2, y2}), do: :math.sqrt(:math.pow(x1 - x2, 2) + :math.pow(y1 - y2, 2))

  # How much of a pixel lies inside, from the signed distance at its centre.
  defp coverage(distance, px), do: (0.5 - distance / px) |> max(0.0) |> min(1.0)

  defp mix({r1, g1, b1}, {r2, g2, b2}, t) do
    {round(r1 + (r2 - r1) * t), round(g1 + (g2 - g1) * t), round(b1 + (b2 - b1) * t)}
  end

  defp encode(width, height, rows) do
    # 8 bits per channel, colour type 6 (RGBA), default compression,
    # filter and no interlace.
    header = <<width::32, height::32, 8, 6, 0, 0, 0>>

    <<137, "PNG", 13, 10, 26, 10>> <>
      chunk("IHDR", header) <> chunk("IDAT", :zlib.compress(rows)) <> chunk("IEND", <<>>)
  end

  defp chunk(type, data) do
    <<byte_size(data)::32, type::binary, data::binary, :erlang.crc32(type <> data)::32>>
  end
end
