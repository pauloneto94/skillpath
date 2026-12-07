defmodule Mix.Tasks.Skillpath.IconsTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.Skillpath.Icons

  test "draws a valid RGBA PNG of the asked size" do
    png = Icons.png(48, :rounded)

    assert <<137, "PNG", 13, 10, 26, 10, 13::32, "IHDR", 48::32, 48::32, 8, 6, _::binary>> = png
    assert binary_part(png, byte_size(png) - 8, 4) == "IEND"
  end

  test "the rounded icon has transparent corners, the full-bleed one does not" do
    assert alpha_at(Icons.png(32, :rounded), 0, 0) == 0
    assert alpha_at(Icons.png(32, :full_bleed), 0, 0) == 255
  end

  # Reads one pixel's alpha back from the single IDAT chunk.
  defp alpha_at(png, x, y) do
    <<_sig::binary-size(8), 13::32, "IHDR", width::32, _::binary-size(9), _crc::32, rest::binary>> =
      png

    <<length::32, "IDAT", data::binary-size(length), _::binary>> = rest
    rows = :zlib.uncompress(data)
    stride = 1 + width * 4
    :binary.at(rows, y * stride + 1 + x * 4 + 3)
  end
end
