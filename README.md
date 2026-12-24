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

Mountain opts into stone's BEAM-style process preemption by requiring `std/beam`,
enabling preemptive reduction ticks and process stack guards for its HTTP request
processes. Plain stone programs that require only `std/process` keep the
zero-overhead default.

## Modules

- `Mountain::Application` — route table, scopes, middleware, static files,
  before/after hooks, pre-routing hooks, 404/405/500 handling, `run(port)`.
- `Mountain::Router`, `Mountain::Route`, `Mountain::Pipeline`,
  `Mountain::Middleware`, `Mountain::CallbackMiddleware` — routing and
  composable middleware.
- `Mountain::Context` — per-request params, cookies, headers, attributes,
  response helpers and halt state.
- `Mountain::Controller`, `Mountain::View`, `Mountain::Model` — MVC helper mixins.
- `Mountain::Record`, `Mountain::ORM` — ActiveRecord-style models, SQLite
  connection helpers, CRUD/finders, validations/callbacks and associations.
  `Mountain::Controller` supplies the `ctx : Mountain::Context` field and
  `initialize(@ctx)` automatically, so controllers do not repeat constructors.
  Controllers support a Rails-style render DSL:
  `render text: "Saved", status: :see_other`, `render html:`, `render json:`,
  `render plain:`, `render body: ... content_type: ...`, and symbolic statuses via
  `Mountain::Status` / `Mountain::Status.code(:see_other)`.
 - Controllers have the view DSL built in. A simple action can build and
  return its view inline with `html do |h| ... end` or `fragment do |h| ... end`;
  `app.get` / `app.post` / etc. render the returned String automatically using
  the negotiated format and application layout, so no separate view object has
  to be constructed. View modules can also be included directly into a
  controller (`include ProfileView`): their action methods become controller
  methods and return HTML strings, again with no `View.new` call. Handlers that
  write the response directly (`Void`, via `ctx.html`, `ctx.text`, `render`, etc.)
  also work unchanged. Explicit helpers (`get_html`, `post_html`, `get_format`,
  `get_view`) remain available when you want fixed HTML/format behavior or a
  `Mountain::Renderable` view object.
  ```stone
  module ProfileController
    include Mountain::Controller

    def show
      render_html html do |h|
        h.h1 "Hello, " + params.get("name")
      end
    end
  end

  app.get("/profile") do |ctx|
    ProfileController.new(ctx).show
  end
  ```
- Controllers infer each action's view by naming convention:
  `ArticlesController#index` automatically renders `ArticlesIndexView`, and
  `ArticlesController#show` renders `ArticlesShowView`. Views run on the same
  controller instance, so controller fields (`@article`, `@items`, ...) are
  directly accessible in templates, like Rails. A controller action sets fields
  and returns nothing (a normal Void method); actions that respond directly call
  `render` (optionally with status/flash options), `redirect_to`, `head`, etc.
  View source files can be organized by convention and contain only the
  template body; the compiler infers the module and `def render : String`:
  ```text
  views/clients/index.stone               -> ClientsIndexView
  views/clients/create.stone              -> ClientsCreateView
  views/clients/memberships/index.stone   -> Clients::MembershipsIndexView
  ```
  ```stone
  # views/clients/index.stone
  html do |h|
    h.h1 @title
  end
  ```
  ```stone
  module ArticlesIndexView
    include Mountain::RequestView

    def render : String
      html do |h|
        h.h1 @title
      end
    end
  end

  module ArticlesShowView
    include Mountain::RequestView

    def render : String
      html do |h|
        h.h1 "Article"
        h.p @article_id
      end
    end
  end

  module ArticlesController
    include Mountain::ResourceController

    title : String = ""
    article_id : String = ""

    def index
      @title = "Articles"
    end

    def show
      @article_id = params.get("id")
    end

    def create
      redirect_to "/articles", notice: "Created"
    end
  end

  articles_factory : Proc(Mountain::Context, Mountain::ViewResourceActions) = proc do |ctx|
    ArticlesController.new(ctx)
  end
  app.resources("/articles", articles_factory)
  ```
  `render` accepts `status:` (or `status_code:`) plus `notice:`/`alert:` flash
  messages. Views read them with `flash_notice` and `flash_alert`. If no
  companion view exists, missing views return 404.
- `params` is a Rails-style merged, nested parameter bag containing path,
  query, URL-encoded form, multipart, and JSON body parameters (path wins over
  body, body wins over query). Access scalar values with `params.get("id")`,
  nested objects with `params.require("user").get("name")`, and permit fields
  with `params.require("user").permit(["name", "email"])`. JSON bodies are
  parsed when `Content-Type` is `application/json` or `*+json`; `user[name]`
  form keys become nested objects and `tags[]` becomes an array.
- `request` is a Rails-style `Mountain::Request` available in controllers and
  views: `request.method`, `request.path`, `request.fullpath`,
  `request.query_string`, `request.params`, `request.path_parameters`,
  `request.query_parameters`, `request.request_parameters`, `request.headers`,
  `request.header("x-test")`, `request.body`, `request.content_type`,
  `request.media_type`, `request.host`, `request.scheme`, `request.ssl?`,
  `request.remote_ip`, `request.user_agent`, `request.cookies`,
  `request.get?`/`post?`/..., and `request.format`.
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
              h.h1 "Hello, " + params.get("name")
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
        h.h1 "Hello, " + params.get("name")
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
- `Mountain::DB`, `Mountain::JSON`, `Mountain::HTML`, `Mountain::Strings`,
  `Mountain::Time`, `Mountain::Uploads` — application helpers.
- `Mountain::Session` — signed session tokens and cookie header helpers.
- `Mountain::Assets`, `Mountain::Flash`, `Mountain::Response` — asset manifest,
  flash markup and HTTP response helpers.
- `Mountain::Params`, `Mountain::ActionParams`, `Mountain::ParameterGroup`,
  `Mountain::Request`, `Mountain::MethodOverride` — unified nested request
  params, Rails-style request metadata, and `_method` form overrides.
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

## ActiveRecord-style models

`Mountain::Record` provides an ActiveRecord-style model layer backed by SQLite
through `Mountain::ORM`. Models declare typed fields and ordinary Stone methods;
the compiler generates CRUD, finders, row loading and association helpers.

```stone
module User
  include Mountain::Record
  table "users"                     # optional; defaults to pluralized module name

  id : Int = 0
  email : String = ""
  name : String = ""
  created_at : String = ""
  updated_at : String = ""

  validates :email, presence: true, email: true
  before_save :normalize

  def normalize
    @email = @email.strip.downcase
  end

  has_many :posts, foreign_key: "user_id"
end

module Post
  include Mountain::Record

  id : Int = 0
  user_id : Int = 0
  title : String = ""

  belongs_to :user
  validates :title, presence: true
end
```

Configure the connection for standalone use with
`Mountain::ORM.configure(handle)`; in an app, `Std::App.configure(db, root)`
(which sets `Std::App.db`) is used automatically. `Mountain::DatabaseConfig#open`
returns the SQLite handle.

Supported model API:

- Class finders: `find(id)`, `find_by({"email" => email})`, `where(conditions,
  order, limit, offset)`, `where_attributes(attrs, order, limit, offset)`,
  `all(order)`, `first(order)`, `last(order)`, `count(conditions)`,
  `exists?(id)`, `exists_where?(conditions)`.
- Relation chains: `where`, `where_attributes`, `order`, `reorder`, `limit`,
  `offset`, `to_a`, `all`, `first`, `last`, `find`, `find_by`, `count`,
  `exists?`, `length`, `empty?`, `delete_all`, `update_all`. Queries stay lazy
  until materialized (`to_a`, `first`, `last`, `count`).
- Builders/persistence: `build(attrs)`, `create(attrs)`, `update(id, attrs)`,
  `destroy(id)`; instance `assign_attributes(attrs)`, `save`, `update(attrs)`,
  `destroy`, `delete`, `reload`, `persisted?`, `new_record?`, `attributes`,
  `to_h`, `attribute_names`.
- Records with a missing row use an empty model (`persisted? == false`,
  primary key `0`), matching Stone's no-nil model.
- Declarative validations (`validates`) and callbacks (`before_save`,
  `after_commit`, etc.) run through `Mountain::ModelCallbacks`.
- `alias_attribute :field, :db_column` maps a model field to a differently
  named SQLite column; `virtual :field` keeps an ordinary Stone field out of
  persistence and row loading.
- `has_secure_password` fields (`password`, `password_confirmation`,
  `password_digest`) work with `assign_attributes`; `password_digest` is a
  persisted column while the password fields are virtual.
- Scopes: declared like methods returning a relation:
  ```stone
  scope :active do
    where("active = 1")
  end
  scope :by_title, order: "title asc"
  scope :published, where: "published = 1", order: "id desc", limit: 10
  ```
  Scopes are available on both the model (`Post.active`) and relation chains
  (`Post.active.by_title.limit(5).to_a()`); model and relation methods include
  `where`, `order`, `limit`, `offset`, `first`, `last`, `count`, `exists?`.
- Associations: `belongs_to`, `has_many`, `has_one` with `class_name:`,
  `foreign_key:`, `primary_key:`, `through:`, `source:`, `source_type:`,
  `dependent:` (`destroy`, `delete`, `delete_all`, `nullify`,
  `restrict_with_error`, `restrict_with_exception`), `as:`/`foreign_type:` for
  polymorphic `has_many`/`has_one`, `polymorphic: true` on `belongs_to`,
  `scope:`, `counter_cache:`, `touch:`, `inverse_of:`, `optional:`,
  `required:`, `validate:`, and `autosave:`. `has_many` returns a
  `Mountain::Relation` so associations chain (`user.posts.where(...)`).
  Polymorphic `belongs_to` returns a `Mountain::PolymorphicRecord` wrapper with
  `type_name`, `id`, `attributes` and `get(name)`.
- Field types: `String`, `Int`, `Bool`, `Float`. `id` is the primary key by
  default; use `primary_key "id"` to declare an explicit key.
- `created_at`/`updated_at` columns are populated automatically when present.
- `dependent:` hooks run on destroy; `counter_cache:` updates on create/delete;
  `touch:` updates the parent timestamp on create/update/delete. Polymorphic
  `belongs_to` is typed through a wrapper because Stone has no union/module
  value types; `validate:` and `autosave:` are accepted as metadata.

## Schema, migrations, and seeds

`Mountain::Schema` provides a Rails-like schema builder; `Mountain::Migration`
and `Mountain::Migrator` add versioned migrations tracked in
`schema_migrations`.

Migrations live in `db/migrate/` with a Rails timestamp filename. The
timestamp is the migration version; `Mountain::Migration` is inferred for
files in that directory, and `def change` is automatically reversible for
common schema operations:

```stone
# db/migrate/20261223000001_create_users.stone
module CreateUsers
  def change
    create_table :users do |t|
      t.string :email, null: false, unique: true
      t.string :name, default: ""
      t.boolean :active, default: true
      t.float :score, default: 0.0
      t.timestamps
    end
    add_index :users, :email, unique: true
  end
end
```

Symbols and strings are both accepted for schema names/types. `change`-only
migrations reverse automatically on rollback (`create_table` → `drop_table`,
`add_column` → `remove_column`, `add_index` → `remove_index`, renames →
inverse renames). For non-reversible operations (`drop_table`, `execute`, or
`remove_column` without a type), define explicit `up`/`down` methods, or use
`remove_column :users, :email, :string` to make it reversible.

Require the directory from the application/DB setup binary so the compiler
registers every migration module:

```stone
require "./db/migrate"
Mountain::Migrator.migrate            # runs pending migrations and refreshes db/schema.stone
Mountain::Migrator.status             # ["20261223000001|up", ...]
Mountain::Migrator.pending            # unapplied versions
Mountain::Migrator.rollback_steps(1)  # revert latest migration and refresh schema
Mountain::Migrator.registered_versions
```

Explicit `version "..."` and `include Mountain::Migration` still work for
one-off/manual migrations. Migrations with no version anywhere remain usable
via the manual `Migrator.up`/`Migrator.down` API.

Manual migration entry points remain available for one-off migrations:

```stone
Mountain::Migrator.up("20261223000001", CreateUsers.new)
Mountain::Migrator.down("20261223000001", CreateUsers.new)
```

Seeds live in `db/seeds.stone` as a `Seeds.run` entry point:

```stone
# db/seeds.stone
module Seeds
  def self.run
    # idempotent default/admin/content setup
    User.find_by_email("admin@example.com")
  end
end
```

```stone
require "./db/seeds"
Mountain::Seeds.run
Mountain::DatabaseTasks.migrate
Mountain::DatabaseTasks.seed
Mountain::DatabaseTasks.setup    # migrate then seed
Mountain::DatabaseTasks.status
Mountain::DatabaseTasks.rollback(1)
```

After `migrate`/`rollback_steps` (and `DatabaseTasks.migrate`/`rollback`),
Mountain refreshes `db/schema.stone` from the live database like
`rails db:migrate`. Override the destination with
`Mountain::SchemaDumper.set_schema_path("path")` or `MOUNTAIN_SCHEMA_PATH`;
disable auto-dumping with
`Mountain::SchemaDumper.set_dump_after_migration(false)`.

### Rake-style tasks

Declare named tasks at module scope or at the top level of a task file:

```stone
module Tasks::Db
  task "db:migrate", "Run pending migrations" do
    ok = Mountain::DatabaseTasks.migrate()
    panic("db:migrate failed") unless ok
  end

  task "db:seed", "Run seeds" do
    Mountain::DatabaseTasks.seed()
  end
end

task "demo:hello", "Top-level task" do
  puts "hello"
end
```

Task names may be strings or symbols (`task :demo`). The description argument
is optional. Task blocks run without parameters; read CLI arguments after the
task name with `Mountain::Rake.arguments()`.

Wire the CLI in an application entry point before starting the server:

```stone
def start
  if Mountain::Rake.command?(Std::Env.args)
    Mountain::Rake.run_argv(Std::Env.args)
    Std::Process.exit_current("normal")
    return
  end
  # ... normal app/server startup
end
```

Then run:

```sh
./app rake list
./app rake demo:hello
./app rake db:seed
./app task db:migrate
```

APIs:

- `Mountain::Rake.run("db:migrate") : Bool`
- `Mountain::Rake.names : Array(String)`
- `Mountain::Rake.descriptions : Array(String)`
- `Mountain::Rake.list : String`
- `Mountain::Rake.command?(argv) : Bool`
- `Mountain::Rake.run_argv(argv) : Bool`
- `Mountain::Rake.arguments : Array(String)`

The compiler collects all `task` blocks into `MountainTaskRunner`; duplicate
task names fail compilation, and unknown CLI tasks print the available task
list and exit non-zero.

### Schema file

`Mountain::SchemaDumper` mirrors Rails' `db/schema.rb` using `db/schema.stone`:

```stone
Mountain::SchemaDumper.dump("db/schema.stone")
content = Mountain::SchemaDumper.dump_string()
```

The generated file is Rails-like: no `module`/`def` wrapper and no `s.`
receiver:

```stone
Mountain::Schema.define(version: "20261223000001") do
  create_table "users" do |t|
    t.string "email", null: false
    t.timestamps
  end
  add_index "users", "email", unique: true
end
```

`Mountain::Schema.define` blocks rewrite unqualified `create_table`,
`add_index`, and other schema DSL calls onto the implicit DSL receiver.
`Schema.define` records the given version in `schema_migrations`. The compiler
also recognizes `db/schema.stone` and wraps its top-level statements into a
lazy `Schema.load`, so simply requiring the file does not execute the schema.
Require it in the app/DB setup binary and load it with:

```stone
require "./db/schema"
Mountain::DatabaseTasks.schema_load
Mountain::SchemaDumper.load
Mountain::DatabaseTasks.dump_schema("db/schema.stone")
```

Block-form migrations and schema.rb-style definitions are also supported:

```stone
Mountain::Migrator.run("20261223000002") do |m|
  m.add_column "users", "age", "integer"
end

Mountain::Schema.define(version: "20261223000002") do |s|
  s.create_table "posts" do |t|
    t.references "user", null: false, foreign_key: true
    t.string "title", null: false
    t.timestamps
  end
  s.add_index "posts", "title"
end
```

Table builder methods include `string`, `text`, `integer`/`int`/`bigint`,
`boolean`, `float`, `decimal`, `datetime`, `timestamp`, `date`, `time`,
`json`/`jsonb`, `binary`, `references`, `timestamps`, `index`, and
`foreign_key`. Schema methods include `create_table`, `drop_table`,
`rename_table`, `add_column`, `remove_column`, `rename_column`, `add_index`,
`remove_index`, and `execute`. `create_table` adds an integer `id` primary key
by default (`id: false` disables it; `primary_key: "other"` renames it).

## Routes

Rails-style routes can be drawn on an application or through `Mountain::Routes`:

```stone
app.routes.draw do
  root to: "pages#home"

  get "/about", to: "pages#about"
  post "/contacts", to: "contacts#create"

  scope :v1 do
    get "/status", to: "status#show"
  end

  namespace :admin, path: "admin" do
    resources :articles, only: [:index, :show, :new, :create, :edit, :update, :destroy]
  end

  resources :articles do
    resources :comments, only: [:index, :create, :destroy]
  end

  resources :posts, :bookmarks, only: :index

  resources :articles do
    collection do
      get :search
    end

    member do
      post :publish
    end
  end

  resources :articles do
    get :preview, on: :member
    get :search, on: :collection
  end

  match "/health", to: "status#show", via: [:get, :post]
end
```

String and symbol names are interchangeable, as in Rails: `resources :articles`
and `resources "articles"` are equivalent. Route options accept Rails literals:
`only: :show`, `only: [:index, :show]`, `except: [:destroy]`,
`via: [:get, :post]`, `controller: :pages`, `action: :show`, `path:`, `param:`,
and `as:`.

`to:` targets use controller naming conventions:

- `"pages#home"` -> `PagesController#home`
- `"admin/articles#show"` -> `Admin::ArticlesController#show`
- `"contacts#create"` -> `ContactsController#create`

`get`, `post`, `put`, `patch`, `delete`, `head`, `options`, `match`, and `any`
also accept `controller:` and `action:` options instead of `to:`. Inside a
`resources` block, `collection` and `member` blocks and
`get :preview, on: :member` / `get :search, on: :collection` are supported.

The compiler generates the controller name dispatcher for concrete
`Mountain::ControllerBase` controllers. Controller names are snake_case paths
based on the module namespace (`Admin::ArticlesController` ->
`admin/articles`). `resources` supports `only:`, `except:`, `param:`,
`controller:`, and `path:` options, multiple resource names, nested resource
blocks, and singular `resource` is also available. Route handlers auto-render
companion action views; actions that write a response or redirect work
directly. `Mountain::Routes.draw(app) do ... end` and
`app.draw_routes do ... end` are equivalent entry points. Route blocks use
implicit mapper receivers, so `root`, `get`, `resources`, `scope`, and
`namespace` are called without a `r.` prefix.

## Tests

Mountain's suite is written with the stone spec framework:

```sh
./test.sh                 # runs all spec/**/*_spec.stone via `stonec spec`
./test.sh --release       # compile the spec binary with --release
./test.sh -e page-cache   # filter examples
```

`test.sh` uses `stonec` from `PATH` (installed via `make install` in the stone
repo), falling back to the sibling `../stone/build/stonec`; override with
`STONEC=`.
