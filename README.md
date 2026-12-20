# Mountain

Mountain is a web framework for the Tash language. It provides a Rails-like
MVC stack over `Std::Http` and the Tash standard library: routing, scoped
middleware, controllers, views, models, request context, page caching, signed
session cookies, HTML/JSON helpers, upload validation, flash messages and
response helpers.

Mountain is distributed as a Tash chip.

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

```tash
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
- `Mountain::Controller`, `Mountain::View`, `Mountain::Model` — fieldless MVC
  helper mixins for resource modules. Controllers support a Rails-style render DSL:
  `render text: "Saved", status: :see_other`, `render html:`, `render json:`,
  `render plain:`, `render body: ... content_type: ...`, and symbolic statuses via
  `Mountain::Status` / `Mountain::Status.code(:see_other)`.
- View-returning actions can omit `render`: declare `def show : Mountain::Renderable`
  returning a view object, and register the route with `app.get_view` (also
  `post_view`, `put_view`, `patch_view`, `delete_view`, `any_view`). The returned
  view is rendered automatically unless the action already wrote a response.
- `Mountain::DB`, `Mountain::JSON`, `Mountain::HTML`, `Mountain::Strings`,
  `Mountain::Time`, `Mountain::Uploads` — application helpers.
- `Mountain::Session` — signed session tokens and cookie header helpers.
- `Mountain::Assets`, `Mountain::Flash`, `Mountain::Response` — asset manifest,
  flash markup and HTTP response helpers.
- `Mountain::Params`, `Mountain::MethodOverride` — request parsing and
  `_method` form overrides.
- `Mountain::PageCache` — optional in-process page cache middleware.

Mountain uses a `Std::App::Application` trait bridge so `Mountain::Application`
can be mounted on the HTTP server without handler closures capturing locals.

## Tests

Mountain's suite is written with the Tash spec framework:

```sh
./test.sh                 # runs all spec/**/*_spec.tash via `tashc spec`
./test.sh --release       # compile the spec binary with --release
./test.sh -e page-cache   # filter examples
```

`test.sh` delegates to the sibling Tash compiler (`../crystal/rubytest/build/tashc`
by default, override with `TASHC=`).
