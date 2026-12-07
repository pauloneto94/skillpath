defmodule SkillpathWeb.PwaTest do
  use SkillpathWeb.ConnCase, async: true

  test "the manifest is served and points at icons that exist", %{conn: conn} do
    conn = get(conn, "/manifest.webmanifest")

    assert response_content_type(conn, :json) =~ "application/manifest+json"
    manifest = JSON.decode!(response(conn, 200))

    assert %{"start_url" => "/", "scope" => "/", "display" => "standalone"} = manifest
    assert Enum.any?(manifest["icons"], &(&1["purpose"] == "maskable"))

    for %{"src" => src, "sizes" => sizes} <- manifest["icons"] do
      [width, _] = String.split(sizes, "x")
      icon = get(build_conn(), src)
      assert <<137, "PNG", _::binary-size(12), w::32, _::binary>> = response(icon, 200)
      assert Integer.to_string(w) == width
    end
  end

  test "the service worker is served from the root", %{conn: conn} do
    conn = get(conn, "/sw.js")
    assert response(conn, 200) =~ "addEventListener(\"fetch\""
    assert response_content_type(conn, :js) =~ "javascript"
  end

  test "pages link the manifest and the touch icon", %{conn: conn} do
    html = conn |> get("/") |> html_response(200) |> LazyHTML.from_document()

    assert LazyHTML.attribute(LazyHTML.query(html, "link[rel=manifest]"), "href") == [
             "/manifest.webmanifest"
           ]

    refute Enum.empty?(LazyHTML.query(html, "link[rel=apple-touch-icon]"))
    refute Enum.empty?(LazyHTML.query(html, "meta[name=theme-color]"))
  end
end
