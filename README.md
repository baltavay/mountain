# Mountain

A Rails-like web framework for the Stone language.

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

Install and require:

```sh
./build/chips install
```

```stone
require "mountain"

module App::Main
  def start
    app = Mountain::Application.new
    app.static("public")
    app.routes.draw do
      root "pages#home"
      resources :articles
    end
    app.run(3004)
  end
end

App::Main.new.start
```

## Configuration

Mountain loads YAML config files and supports Rails-style environment sections:

```yaml
# config/database.yml
default: &default
  adapter: sqlite3
  pool: 5
  timeout: 5000

development:
  primary:
    <<: *default
    database: db/development.db
```

```stone
app.configure(".")
app.app_config.get("app.name")
app.config_for("settings")
app.database_config.open
app.credentials.dig("service.token")
```

Also supported: `config/application.yml`, `config/settings.yml`,
`config/environments/<env>.yml`, `config/locales/<locale>.yml`, encrypted
`config/credentials/<env>.yml.enc`, `MOUNTAIN_<KEY>` overrides, and simple
ERB expressions in YAML.

## Routes

```stone
app.routes.draw do
  root "pages#home"

  get "/about", to: "pages#about"
  match "/health", to: "status#show", via: %i[get post]

  scope "/v1" do
    get "/status", to: "status#show"
  end

  namespace :admin do
    resources :articles, only: %i[index show new create edit update destroy]
  end

  resources :articles do
    resources :comments, only: %i[index create destroy]
  end
end
```

## Controllers and views

```stone
module ArticlesController
  include Mountain::ResourceController

  def index
    @articles = Article.all.to_a
  end

  def show
    @article = Article.find(params.int("id"))
  end
end
```

`ArticlesController#index` renders `ArticlesIndexView` from `views/articles/index.stone`:

```stone
html do |h|
  h.h1 "Articles"
  @articles.each do |article|
    h.p article.title
  end
end
```

## ORM

```stone
module Article
  include Mountain::Record

  validates :title, presence: true, length_max: 200

  scope :published do
    where("published = 1")
  end

  belongs_to :author, class_name: "User", foreign_key: "author_id"
  has_many :comments, class_name: "Comment", foreign_key: "article_id", dependent: "destroy"
end
```

```stone
Article.create({"title" => "Hello"})
Article.create(title: "Hello", published: true)
group = params.require("article").permit_group(["title", "body"])
Article.create(group)
article.update(group)
Article.published.order("created_at desc").limit(10).to_a
Article.find(1).comments.where("approved = 1").count
```

ActiveRecord-style `where` accepts keyword/hash equality conditions, raw SQL with
`?` or `:name` placeholders, and chains without mutating the relation:

```stone
Article.where(published: true).order("created_at desc").limit(10).to_a
Article.where({"published" => true, "category_id" => 5})
Article.where("slug = ?", slug)
Article.where("id = ? and slug = ?", [id, slug])
Article.where("id = :id", {"id" => id})
Article.where_not(published: true)
Article.where_in("id", [1, 2, 3])
Article.where_null("deleted_at")
Article.where(name: "A").or(Article.where(name: "B"))
Article.where(published: true).pluck("title")
Article.where(published: true).ids
```

Hash keywords accept String, Symbol, Int, Float, and Bool values; values are
coerced to SQL strings (`true` → `1`, `false` → `0`). Keyword arguments are
packed into the trailing `Hash(String, String)` parameter by the compiler for
`where`, `where_not`, `find_by`, `create`, `build`, and `update`. `where`
no longer takes positional `order`, `limit`, or `offset` arguments — use the
relation methods `.order`, `.limit`, `.offset`, `.page`, and `.per`.

Stone has no `nil`, heterogeneous `Hash` values, or reserved-word method
names: use `where_null`/`where_not_null` for SQL `NULL`, `where_in`/
`where_not_in` for arrays, and `where_not` instead of `where.not`.

Models declare no attributes by default. The compiler reads `db/schema.stone`
and generates typed fields for `Article` from the `articles` table; the default
table name is the pluralized, snake-cased model name. `table "..."` remains an
override, and explicit field declarations remain available for tables not in
the schema or for non-column model state. A method with the same name as a
column shadows the generated getter (use `@column` inside the model for the raw
stored value).

### Single-table inheritance

STI uses one shared table and a type column:

```stone
module Resource
  include Mountain::Record
  sti_column "type"
  abstract true

  scope :ordered, order: "position asc, id asc"
end

module Product
  include Resource

  has_many :images, class_name: "ProductImage", foreign_key: "resourceable_id"
end

module ProductImage
  include Resource
end
```

Subclasses inherit the base table, fields, associations, validations, scopes,
and callbacks. Every query is automatically scoped with its type:

```stone
Product.create({"name" => "Steel"})  # stores type = "Product"
Product.find(1)                     # only matches Product rows
Product.count                       # only counts Product rows
Product.where(name: "Steel")        # hash condition + product scope
Product.where("name != ?", "Steel") # placeholder condition + product scope
```

`sti_type "CustomType"` overrides the stored value (default: module name).
The type column is assigned on `new`/`build`/`create`/`save` and cannot be
changed by mass assignment. `abstract true` prevents instantiating the base
model directly. Associations targeting an STI subclass keep both their class
and type scope, including `dependent: :destroy`.

`create`/`build`/`update`/`save` accept either a `Hash(String, String)` or a strong-params
`Mountain::ParameterGroup`. ParameterGroup submissions assign permitted scalar
columns present on the model, call `save` (or `update`), then automatically
persist `accepts_nested_attributes_for` associations and `has_one_attached`
uploads. Both multipart form fields and JSON values (data URIs or
`{"filename","content_type","data"}` base64 objects) are accepted; nested rows
support `_destroy` and `reject_if: :all_blank`. `has_one_attached :cover, variant: "compressed"`
also generates `record.cover` (default variant URL) and `record.cover("thumb")`
(overload with explicit variant), both delegating to the model's
`__orm_attachment_url(name, variant)` hook. `Mountain::ParameterGroup` and Hash
overloads coexist through Stone's method
overloading. Strong parameters live in controllers, Rails-style:
`params.require("article").permit_group([...], [nested keys])` returns a filtered
group; scalar keys, nested attribute groups, and uploads outside the explicit
allowlists are ignored before they reach the model.

## Migrations and schema

```stone
# db/migrate/20261225000001_create_articles.stone
module CreateArticles
  def change
    create_table :articles do |t|
      t.string :title, null: false
      t.boolean :published, default: false
      t.timestamps
    end
    add_index :articles, :published
  end
end
```

```stone
Mountain::DatabaseTasks.migrate
Mountain::DatabaseTasks.rollback
Mountain::DatabaseTasks.seed
Mountain::DatabaseTasks.setup
Mountain::DatabaseTasks.dump_schema
Mountain::DatabaseTasks.schema_load
```

## CLI and credentials

```stone
if Mountain::CLI.command?(Std::Env.args)
  Mountain::CLI.run_argv(Std::Env.args, ".")
  Std::Process.exit_current("normal")
else
  app.run(3004)
end
```

```sh
bin/mountain build
bin/mountain build --release
bin/mountain server
bin/mountain server --port 3000
bin/mountain db:migrate
bin/mountain credentials:edit -e development
bin/mountain credentials:show -e development
bin/mountain generate model Post title:string published:boolean
bin/mountain generate migration AddSlugToPosts slug:string
bin/mountain generate controller Admin/Posts index show
bin/mountain generate scaffold Product name:string price:float
bin/mountain rake list
```

`mountain build` uses the fast tinygen native backend. `--release` uses
tinygen's C99 output with `cc -O2`. `mountain server` watches `src/`, `db/`,
and `config/` for `.stone`/YAML changes, rebuilds with tinygen, and restarts
the app.

Credentials use Rails layout: `config/credentials/<env>.key` (or
`config/master.key`), `config/credentials/<env>.yml.enc`, and
`config/credentials.yml.enc`. Set `EDITOR` for `credentials:edit`.

## Tasks

```stone
module Tasks::Demo
  task "demo:hello", "Say hello" do
    puts "hello"
  end
end
```

## Testing

```sh
./test.sh
```
