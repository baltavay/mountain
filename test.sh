#!/usr/bin/env bash
set -u

ROOT="$(cd "$(dirname "$0")" && pwd)"
TASHC="${TASHC:-$ROOT/../crystal/rubytest/build/tashc}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
pass_test() { echo "ok: $1"; pass=$((pass + 1)); }
fail_test() { echo "FAIL: $1"; fail=$((fail + 1)); }

PORT=$((19500 + ($$ % 1000)))
mkdir -p "$TMP/public/css"
printf 'body { color: red; }\n' > "$TMP/public/css/probe.css"
sqlite3 "$TMP/mvc.db" "create table widgets (id integer primary key, name text); insert into widgets (name) values ('a'), ('b');"

cat > "$TMP/app.tash" <<TASH
require "$ROOT/src/mountain"

module AddHeader
  include Mountain::Middleware
  def call(ctx : Mountain::Context, nxt : Proc(Void))
    ctx.header("X-MW", "outer")
    nxt.call
    ctx.header("X-After", "done")
  end
end

module ProbeView
  include Mountain::View
  def render(name : String) : String
    "<p>" + h(name) + "</p>"
  end
end

module ProbeController
  include Mountain::Controller
  ctx : Mountain::Context
  def initialize(@ctx : Mountain::Context)
  end
  def show
    name = @ctx.query_param("name")
    render_html(ProbeView.new.render(name))
  end
end

module ProbeModel
  include Mountain::Model
  db : Int
  table : String
  def initialize(@db : Int)
    @table = "widgets"
  end
end

app = Mountain::Application.new
app.use(AddHeader.new)
app.static("$TMP/public")

app.get("/") do |ctx|
  ctx.html("home")
end

app.get("/mvc") do |ctx|
  ProbeController.new(ctx).show
end

app.get("/model") do |ctx|
  res = Std::Sqlite.open("$TMP/mvc.db")
  if res.ok?
    model = ProbeModel.new(res.value)
    ctx.text("widgets=" + model.scalar("select count(*) from widgets"))
  else
    ctx.text("db-error")
  end
end

app.get("/users/:id") do |ctx|
  ctx.text("user " + ctx.path_param("id") + " q=" + ctx.query_param("q") + " cookie=" + ctx.cookie("a"))
end

app.patch("/users/:id") do |ctx|
  ctx.text("patched " + ctx.path_param("id"))
end

app.post("/form") do |ctx|
  ctx.text("name=" + ctx.form_param("name"))
end

app.delete("/method") do |ctx|
  ctx.text("override " + ctx.effective_method + " " + ctx.method)
end

app.get("/helpers") do |ctx|
  slug = Mountain::Strings.slugify("Привет мир")
  escaped = Mountain::HTML.esc("<b>x</b>")
  opt = Mountain::JSON.parse("{\"a\":\"b\"}")
  val = Mountain::JSON.str(opt, "a")
  ctx.text("slug=" + slug + "|esc=" + escaped + "|json=" + val)
end

app.get("/session") do |ctx|
  fp = Mountain::Session.fingerprint("secret-hash")
  tok = Mountain::Session.issue(7, fp, 1000, "key")
  uid = Mountain::Session.verify(tok, fp, 1010, "key", 100)
  bad = Mountain::Session.verify(tok, fp, 1010, "other", 100)
  ctx.text("uid=#{uid}|bad=#{bad}")
end

app.before_routing do |ctx|
  if ctx.query_param("halt") == "1"
    ctx.halt(403, "stopped")
  end
end

app.get("/headers") do |ctx|
  ctx.set_header("X-Replaced", "one")
  ctx.set_header("x-replaced", "two")
  ctx.add_header("X-Multi", "a")
  ctx.add_header("X-Multi", "b")
  ctx.set_cookie("sid", "abc")
  ctx.text("in=" + ctx.request_header("X-In") + "|has=" + "#{ctx.has_header?("X-Replaced")}")
end

app.run($PORT)
TASH

if "$TASHC" --release "$TMP/app.tash" -o "$TMP/app" >"$TMP/compile.log" 2>&1; then
    pass_test "compile"
else
    cat "$TMP/compile.log" >&2
    fail_test "compile"
fi

if [ -x "$TMP/app" ]; then
    "$TMP/app" >"$TMP/server.log" 2>&1 &
    PID=$!
    trap 'kill $PID 2>/dev/null || true; rm -rf "$TMP"' EXIT
    ready=0
    for _ in $(seq 1 100); do
        if curl -s -o /dev/null "http://127.0.0.1:$PORT/" 2>/dev/null; then
            ready=1
            break
        fi
        sleep 0.05
    done
    if [ "$ready" -ne 1 ]; then
        cat "$TMP/server.log" >&2
        fail_test "server-ready"
    else
        pass_test "server-ready"
    fi

    B="http://127.0.0.1:$PORT"
    get() { curl -s --max-time 3 "$B$1"; }

    if [ "$(get /)" = "home" ]; then pass_test "route-root"; else fail_test "route-root"; fi
    if [ "$(get '/mvc?name=Bob')" = "<p>Bob</p>" ]; then pass_test "mvc-controller-view"; else fail_test "mvc-controller-view"; fi
    if [ "$(get /model)" = "widgets=2" ]; then pass_test "mvc-model"; else fail_test "mvc-model"; fi
    if [ "$(curl -s --max-time 3 -H 'Cookie: a=hello' "$B/users/42?q=hello+world")" = "user 42 q=hello world cookie=hello" ]; then pass_test "params-query-cookie"; else fail_test "params-query-cookie"; fi
    if [ "$(curl -s --max-time 3 -X POST -d 'name=Alice+B' "$B/form")" = "name=Alice B" ]; then pass_test "form-param"; else fail_test "form-param"; fi
    if [ "$(curl -s --max-time 3 -X POST -d '_method=delete' "$B/method")" = "override DELETE POST" ]; then pass_test "method-override"; else fail_test "method-override"; fi
    if [ "$(get /helpers)" = "slug=privet-mir|esc=&lt;b&gt;x&lt;/b&gt;|json=b" ]; then pass_test "helpers"; else fail_test "helpers"; fi
    if [ "$(get /session)" = "uid=7|bad=0" ]; then pass_test "signed-session"; else fail_test "signed-session"; fi
    code=$(curl -s --max-time 3 -o "$TMP/halt.body" -w '%{http_code}' "$B/?halt=1")
    if [ "$code" = "403" ] && [ "$(cat "$TMP/halt.body")" = "stopped" ]; then pass_test "before-routing-halt"; else fail_test "before-routing-halt ($code)"; fi
    curl -s --max-time 3 -H 'X-In: hi' -D "$TMP/hdr" -o "$TMP/body" "$B/headers"
    if [ "$(cat "$TMP/body")" = "in=hi|has=true" ] && \
       grep -qi '^X-Replaced: two' "$TMP/hdr" && [ "$(grep -ci '^X-Replaced:' "$TMP/hdr")" = "1" ] && \
       [ "$(grep -ci '^X-Multi: ' "$TMP/hdr")" = "2" ] && \
       grep -qi '^Set-Cookie: sid=abc' "$TMP/hdr"; then
        pass_test "headers-cookies"
    else
        fail_test "headers-cookies"
    fi
    if [ "$(curl -s -o /dev/null -w '%{http_code}' "$B/css/probe.css")" = "200" ]; then pass_test "static"; else fail_test "static"; fi
fi

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
