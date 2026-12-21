# Mountain

Mountain is a web framework for the stone language. It provides a Rails-like
MVC stack over `Std::Http` and the stone standard library: routing, scoped
middleware, controllers, views, models, request context, page caching, signed
session cookies, HTML/JSON helpers, upload validation, flash messages and
response helpers.

Mountain is distributed as a stone chip.

## Usage

`chips.yml`:

```yaml
name: my_app
version: 0.1.0
dependencies:
  mountain:
    git: git@github.com:baltavay/mountain.git
    branch: main
```

Install it with `chips install`, then load it from the application manifest:

```stone
require "mountain"

module App::Main
  def start
    app = Mountain::Application.new
    app.static("public")
    app.get("/") do |ctx|
      ctx.html("<h1>Hello from Mountain</h1>")
    end
    app.run(3004)
  end
end

App::Main.new.start
```

## Modules

- `Mountain::Application` — route table, scopes, middleware, static files,
  before/after hooks, pre-routing hooks, 404/405/500 handling, `run(port)`.
- `Mountain::Router`, `Mountain::Route`, `Mountain::Pipeline`,
  `Mountain::Middleware`, `Mountain::CallbackMiddleware` — routing and
  composable middleware.
- `Mountain::Context` — per-request params, cookies, headers, attributes,
  response helpers and halt state.
- `Mountain::Controller`, `Mountain::View`, `Mountain::Model` — MVC helper mixins.
  `Mountain::Controller` supplies the `ctx : Mountain::Context` field and
  `initialize(@ctx)` automatically, so controllers do not repeat constructors.
  Controllers support a Rails-style render DSL:
  `render text: "Saved", status: :see_other`, `render html:`, `render json:`,
  `render plain:`, `render body: ... content_type: ...`, and symbolic statuses via
  `Mountain::Status` / `Mountain::Status.code(:see_other)`.
 - View modules can be included directly into a controller; their action methods
  return HTML strings. Register the route with ordinary `app.get` / `app.post` /
  `app.put` / `app.patch` / `app.delete` / `app.any`; a returned String is rendered
  automatically using the negotiated format and application layout. Handlers that
  write the response directly (`Void`, via `ctx.html`, `ctx.text`, `render`, etc.)
  also work unchanged. Explicit helpers (`get_html`, `post_html`, `get_format`,
  `get_view`) remain available when you want fixed HTML/format behavior or a
  `Mountain::Renderable` view object.
- `Mountain::HTML::DSL` (included in `Mountain::View`) provides a Lucky-style
  builder template DSL. `html do |h| ... end` yields a `Mountain::HTML::Builder`
  with block elements (`h.div class: "card" do ... end`), text elements
  (`h.h1 "Hello"`), void elements (`h.img src: ..., alt: ...`), and helpers
  (`h.text`, `h.raw`, `h.doctype`, `h.tag`, `h.text_tag`, `h.void_tag`). The
  standalone form `Mountain::HTML.render do |h| ... end` returns the markup string.
  ```stone
  module ProfileView
    include Mountain::View

    def show : String
      html do |h|
        h.doctype
        h.html lang: "en" do
          h.head do
            h.meta charset: "utf-8"
            h.title "Profile"
          end
          h.body do
            h.main do
              h.h1 "Hello, " + query_param("name")
              h.div class: "card" do
                h.p "Welcome"
              end
            end
          end
        end
      end
    end
  end
  ```
- `Mountain::HTML::Partial` + `Builder#partial` provide reusable partials:
  ```stone
  module BadgePartial
    include Mountain::HTML::Partial

    label : String

    def initialize(@label : String)
    end

    def render_partial(builder : Mountain::HTML::Builder) : Void
      builder.span @label, class: "badge"
    end
  end
  ```
  Inside any HTML builder block: `h.partial(BadgePartial.new("New"))`.
  Partials write into the parent builder, so nested partials share one buffer.
- `Mountain::Layout` + `Application#layout` wrap view fragments in a single
  application shell instead of repeating the HTML5 document per view. Views
  return `fragment do |h| ... end`; configure the layout before registering
  view routes:
  ```stone
  module ApplicationLayout
    include Mountain::View
    include Mountain::Layout

    def wrap(content : String, ctx : Mountain::Context) : String
      title = ctx.attr("page_title")
      title = "My App" if title == ""
      html do |h|
        h.doctype
        h.html lang: "en" do
          h.head do
            h.meta charset: "utf-8"
            h.title title
          end
          h.body do
            h.header do
              h.nav do
                h.a "Home", href: "/"
              end
            end
            h.main do
              h.raw content
            end
          end
        end
      end
    end
  end

  module ProfileView
    include Mountain::View

    def show : String
      set_context_attr("page_title", "Profile")
      fragment do |h|
        h.h1 "Hello, " + query_param("name")
        h.partial(BadgePartial.new("Profile"))
      end
    end
  end

  app.layout(ApplicationLayout.new)
  app.get("/profile") do |ctx|
    ProfileController.new(ctx).show
  end
  ```
  `Mountain::Layouts::None` is the default passthrough layout. Use
  `app.get_html_with_layout(pattern, layout, handler)` (also `post_html_with_layout`,
  `put_html_with_layout`, `patch_html_with_layout`, `delete_html_with_layout`,
  `any_html_with_layout`) to override the layout per route or disable it with
  `Mountain::Layouts::None.new`. `app.get`/`post`/etc. apply the layout only to HTML
  responses; JSON/text/custom formats are not wrapped.
- `Mountain::Formats` / `Mountain::FormatRegistry` / `Mountain::Format` — response
  format negotiation and rendering. Built-in formats are `:html`, `:json`,
  `:text`, `:xml`, `:csv`, and `:js`. Request format precedence is path extension
  (`/items.json`), `?format=json`, then `Accept`; default is HTML.
- `Mountain::Responder` + `Controller#respond_to` provide Rails-style format
  branches:
  ```stone
  def show : String
    respond_to do |fmt|
      fmt.on(:html) do
        html do |h|
          h.h1 "Item"
        end
      end
      fmt.on(:json) do
        Std::Json.stringify(Std::Json.from_string("ok"))
      end
      fmt.any do
        "fallback"
      end
    end
  end
  ```
  `fmt.on(:symbol)` writes the block's returned String using that format's content
  type unless the block already wrote a response; unmatched requests get 406.
  Register the route with ordinary `app.get`/`post`/etc. (the `get_format` family
  remains as an explicit alias). `format` / `format_symbol` return the negotiated
  format on controllers, and `render_format(format, body, :created)` renders with
  an explicit format and symbolic status.
- Custom formats are chips. A chip implements `Mountain::Format` and registers
  itself on the app:
  ```stone
  # chips/my_pdf/src/my_pdf.stone
  require "mountain"

  module MyPdfFormat
    include Mountain::Format

    def symbol : Symbol
      :pdf
    end

    def name : String
      "pdf"
    end

    def content_type : String
      "application/pdf"
    end

    def extension : String
      "pdf"
    end
  end

  module MyPdfChip
    def self.install(app : Mountain::Application)
      app.register_format(MyPdfFormat.new)
    end

    def self.render_report(title : String) : String
      # Produce PDF bytes (or use a native/binary chip helper).
      return "%PDF-1.4"
    end
  end
  ```
  Application wiring:
  ```stone
  require "mountain"
  require "my_pdf"

  app = Mountain::Application.new
  MyPdfChip.install(app)
  ```
  Then a controller can handle `fmt.on(:pdf) do MyPdfChip.render_report("Q1") end`;
  `/reports.pdf`, `?format=pdf`, and `Accept: application/pdf` all select it.
  Excel/xlsx formats follow the same pattern with
  `content_type "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"`
  and extension `"xlsx"`.
- `Mountain::ResourceActions` includes `Mountain::ResourceDefaults`, which provides
  the default 404 REST actions for controllers that do not implement every action.
- `Mountain::DB`, `Mountain::JSON`, `Mountain::HTML`, `Mountain::Strings`,
  `Mountain::Time`, `Mountain::Uploads` — application helpers.
- `Mountain::Session` — signed session tokens and cookie header helpers.
- `Mountain::Assets`, `Mountain::Flash`, `Mountain::Response` — asset manifest,
  flash markup and HTTP response helpers.
- `Mountain::Params`, `Mountain::MethodOverride` — request parsing and
  `_method` form overrides.
- `Mountain::PageCache` — optional in-process page cache middleware.
- `Mountain::Environment` — active environment from `MOUNTAIN_ENV`, `STONE_ENV`,
  or `RAILS_ENV` (default `development`) with `production?`, `development?`,
  `test?`, and `is?(name)`.
- `Mountain::Config` — JSON configuration loaded from `config/settings.json`,
  `config/environments/<env>.json`, then `config/mountain.json`; dotted keys,
  sections, integer/boolean accessors, and `MOUNTAIN_*` environment overrides
  (`MOUNTAIN_APP_NAME` for `app.name`). `app.configure(root)` loads config,
  credentials, database config, and i18n together.
- `Mountain::Credentials` — AES-256-GCM encrypted credential store
  (`config/credentials/<env>.json.enc` with `config/master.key` or
  `config/credentials/<env>.key` or `MOUNTAIN_MASTER_KEY`). Supports
  `dig("service.token")`, `get`, `get_int`, `get_bool`, `secret_key_base`,
  `save_json`, and static `encrypt`/`decrypt` helpers.
- `Mountain::DatabaseConfig` — environment-aware database settings from
  `config/database.json` (primary or named connections; `STONE_DB` and
  `DATABASE_URL=sqlite3:path` overrides), with `open`/`open_named` returning
  `Result(Int, String)`.
- `Mountain::I18n` + `Mountain::I18nMiddleware` — locale files under
  `config/locales/<locale>.json` (flat or locale-wrapped JSON), `config/i18n.json`
  defaults/available locales/fallbacks, `?locale=`, cookie and
  `Accept-Language` resolution, dotted keys, and `%{name}` interpolation via
  `ctx.t(key)` / `translate_param`.
- `Mountain::CSP` + `Mountain::CSPMiddleware` — configurable
  `Content-Security-Policy` (`Report-Only` optional) with directive helpers,
  optional per-request nonces (`with_nonce`, `ctx.attr("csp_nonce")`), and
  `app.csp(policy)`. The runtime no longer hardcodes a CSP header.
- `Mountain::MiddlewareStack` — Rails-like stack configuration on
  `app.middleware`: `use(mw, name)`, `insert_before`, `insert_after`, `swap`,
  `delete`, `clear`, and `names_copy`.
- Streaming and realtime routes:
  - `app.sse("/events") do |stream| ... end` — chunked `text/event-stream`
    response; `Mountain::SSEStream` exposes `write`, `event`, `comment`, `retry`,
    `close`, and `closed?`. Handlers run on a dedicated connection thread.
  - `app.websocket("/ws") do |ws| ... end` — RFC 6455 upgrade and frame handling;
    `Mountain::WebSocket` exposes `send_text`, `send_binary`, `receive` (blocking;
    `""` on close), `close`, and `closed?`.
  - `app.enable_http2(true)` — cleartext HTTP/2 (`h2c` prior knowledge) through
    libnghttp2. Normal HTTP/1.1 clients on the same port are unaffected.

Mountain uses a `Std::App::Application` trait bridge so `Mountain::Application`
can be mounted on the HTTP server without handler closures capturing locals.

## Tests

Mountain's suite is written with the stone spec framework:

```sh
./test.sh                 # runs all spec/**/*_spec.stone via `stonec spec`
./test.sh --release       # compile the spec binary with --release
./test.sh -e page-cache   # filter examples
```

`test.sh` delegates to the sibling stone compiler (`../stone/build/stonec`
by default, override with `STONEC=`).
