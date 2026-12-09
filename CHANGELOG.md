# dbt_dataengineers_materializations Changelog

## 1.4.0 - Immutable Table Column Defaults

### Added
* `immutable_table` materialization (both standard and hybrid variants) now supports column-level `DEFAULT` clauses, configured via `default: "<sql expression>"` under a column's `config.meta` in the model's schema YAML. For standard (non-hybrid) tables, an explicit column list is only emitted in the `CREATE TABLE ... AS SELECT` statement when at least one column defines a `default`; columns without one are listed by name only (type inferred from the `SELECT`), and columns with a default require their `data_type` to be declared in schema YAML. For hybrid tables, the `DEFAULT` clause is inserted into the existing per-column definition alongside `NOT NULL`/`PRIMARY KEY`/`UNIQUE`/`COMMENT`.
* `create_immutable_table_as` now accepts an optional `model` argument (defaults to `none`) so it can inspect column `meta` for defaults; existing call sites were updated to pass `model` through.

### Testing
* Added `test_immutable_table_defaults` asserting a standard immutable table applies a configured column default, verified via `assert_immutable_table_default_applied` checking `INFORMATION_SCHEMA.COLUMNS.COLUMN_DEFAULT`.

## 1.3.0 - Python Stored Procedure Support

### Added
* `stored_procedure` materialization now supports `preferred_language: python`, mirroring the existing `user_defined_function` materialization's Python support. New config options: `runtime_version`, `packages`, `handler_name`, `imports`, `external_access_integrations`, `external_access_integrations_refs` (resolved via the same `_refs` + environment-suffix convention as `user_defined_function` and `external_access_integration`), and `secrets`.
* Added `snowflake_create_python_stored_procedure_statement` macro, generating `CREATE OR REPLACE PROCEDURE ... LANGUAGE PYTHON RUNTIME_VERSION = ... PACKAGES = (...) HANDLER = '...' EXTERNAL_ACCESS_INTEGRATIONS = (...) SECRETS = (...)` DDL. Non-Python procedures are unaffected -- `snowflake__stored_procedure.sql` only dispatches to the new macro when `preferred_language|upper == 'PYTHON'`, otherwise it calls the existing `snowflake_create_stored_procedure_statement` macro exactly as before.

### Testing
* Added `test_stored_procedure_python` (runs in standard CI) asserting a Python stored procedure with `runtime_version`/`packages`/`handler_name` is created correctly (`assert_stored_procedure_python_exists`, which checks `PROCEDURE_LANGUAGE = 'PYTHON'` and the exact `ARGUMENT_SIGNATURE` via `INFORMATION_SCHEMA.PROCEDURES`, not just schema+name, so a same-named non-Python or differently-signed procedure cannot pass it).
* Added `test_stored_procedure_python_eai` (tagged `requires_account_admin`, excluded from standard CI `dbt run` like the existing `external_access_integration` test) for `dbt parse`/`dbt compile` coverage of the `external_access_integrations_refs` branch, referencing the existing `test_external_access_integration` fixture.

### Fixed (PR #42 review)
* `secrets` was rendered via `secrets|join(', ')`, which (being a mapping) iterated keys only and dropped the required `'key'=secret_name` assignment, producing an invalid `SECRETS` clause whenever `secrets` was non-empty. Now renders each mapping entry as `'key'=secret_name` when `secrets` is a mapping, and falls back to joining pre-formatted entries when given as a list (for UDF-style config compatibility).
* An empty `packages` or `imports` list still emitted the clause (`PACKAGES = ('')`), which Snowflake rejects. Both clauses are now omitted when the list is empty.
* `runtime_version`/`handler_name` left unset on a `preferred_language: python` model previously reached the DDL as the literal string `'None'`, so Snowflake (not dbt) rejected the procedure. Both are now validated at compile time via `exceptions.raise_compiler_error`.
* `external_access_integrations_refs` built the environment-suffixed integration name from the literal `ref()` string (the model's logical/file name), not its alias, so a referenced integration model with a custom `override_name`/alias resolved to the wrong, nonexistent integration name. Now resolves the referenced node's actual alias via `resolve_relation_ref` (the same helper `external_access_integration`'s own ref resolution uses) before appending the environment suffix.
* `test_stored_procedure_python_eai.sql`'s dependency/rationale comments used SQL `--` syntax above the Python handler body, which is embedded verbatim as the procedure source -- making it invalid Python. Changed to Python `#` comments (the `{{ ref(...) }}` call inside still gets dbt's normal static dependency extraction regardless of comment style).

## 1.2.0 - Scope Hook Macros to Current Selection/Project

### Added
* `enable_tasks`, `enable_alerts`, `enable_monitorial_monitors`, `stage_file_formats`, and `stage_stages` no longer scan every node in the manifest regardless of which package defined it. They now restrict the graph nodes they operate on via a new shared helper, `scope_nodes_to_selection`, so a task/alert/monitor/stage/file-format node belonging to an *installed package* is no longer swept up into bulk suspend/resume/stage operations unless it is actually part of the current invocation.
* `scope_nodes_to_selection(nodes)` trusts dbt's own built-in `selected_resources` context variable (reflecting the current invocation's `--select`/`--exclude`) only when the invoking command is `run` or `build` (checked via `flags.WHICH`), keeping only nodes whose `unique_id` is in that selection -- including a genuinely empty selection (e.g. `--select tag:nonexistent`), which correctly scopes to zero nodes instead of falling back to the whole project. For every other command -- `run-operation` (which dbt does not populate `selected_resources` for, and which this project's hook macros are explicitly also invoked through directly, e.g. by CI), `parse`, `compile`, `list`, `debug`, etc. -- the helper falls back to scoping by `node.package_name == project_name` (nodes owned by the current/root project), which is always available regardless of invocation command.

### Fixed
* Fixed `scope_nodes_to_selection` conflating "selected_resources is unavailable" with "the current selection matched zero nodes" (both looked like an empty list), which meant an actual `dbt run --select <nothing-matching>` incorrectly fell back to operating on every node in the current project instead of correctly processing none. Gated on `flags.WHICH in ['run', 'build']` instead, which is the only reliable signal for when `selected_resources` can be trusted as-is.
* Fixed `assert_dummy_task_not_resumed.sql` passing vacuously when `SHOW TASKS LIKE 'DUMMY_TASK'` returns zero rows (a missing/renamed/failed-to-create task would silently "prove" package scoping worked). Now asserts exactly one row is found before checking its state.
* Fixed `assert_scope_nodes_to_selection` only checking that the selected node was present and the dummy node absent -- both also true if the helper had taken its project-fallback branch instead (every current-project node also includes the selected model and excludes the different-package dummy task). Now also asserts the result is exactly the single selected node, so the test can only pass if the `selected_resources` branch actually ran.
* Fixed the installation snippet in `README.md` and `scripts/write_readme.py` still pinning the previous release's `revision`; bumped to `1.2.0`.

### Notes
* Two other `graph.nodes.values()` call sites were reviewed and intentionally left unchanged: `resolve_relation_ref` (external_access_integration) resolves one specific named ref and already has its own same-package-wins-else-any-package precedence mirroring `ref()`'s own resolution order; `get_task_node_by_id` looks up a single node by exact `unique_id`. Neither does a type-based bulk scan across all nodes in the graph, so project/selection scoping does not apply.
* `enable_tasks`' root/parent discovery for a selected child task (walking `task_after` via `snowflake_get_task_top_parent_node`/`get_task_node_by_id`) intentionally bypasses `scope_nodes_to_selection`: Snowflake requires a task's entire ancestor chain to be suspended/resumed together for the DAG to actually run, so if a selected child's root parent lives in a different package or is outside the current selection, it is still suspended/resumed. Narrowing this to the selection would leave the DAG in a broken state (child resumed, root never resumed) rather than fix a real scoping gap.

### Testing
* Added `integration_tests/dummy_package`, a local test dependency with a single `task`-materialized model (`dummy_task`, `enabled_targets=[target.name]`), installed alongside the main package in `integration_tests/packages.yml`. CI now suspends `dummy_task` after its own creation (`suspend_dummy_task` run-operation) and then asserts (`assert_dummy_task_not_resumed.sql`) that `dbt run-operation enable_tasks` does *not* resume it again -- proving the `package_name == project_name` fallback branch of `scope_nodes_to_selection` (the only branch CI's `run-operation`-based invocations ever exercise).
* Added `test_scope_nodes_to_selection` (tagged `scope_test_only`, excluded from the main build steps) with a `post_hook` calling `assert_scope_nodes_to_selection`, run via a dedicated `dbt run --select test_scope_nodes_to_selection` CI step so `selected_resources` contains exactly that one node -- proving the `selected_resources` branch of `scope_nodes_to_selection` keeps the selected node and excludes `dummy_task`.

## 1.1.1 - CI Schema Race Condition Fix

### CI
* Fixed a real race condition between `integration-tests` and `integration-tests-fusion` (confirmed on the first push to `main` after both jobs existed): both hardcoded the same `DBT_INTEGRATION_TEST` schema, so one job's `cleanup` step (`DROP SCHEMA ... CASCADE`) could drop the schema out from under the other job's in-progress run. Each job now uses a schema name unique to the workflow run, attempt, and job (`DBT_INTEGRATION_TEST_<run_id>_<run_attempt>_CORE`/`_FUSION`), which also protects against collisions between concurrent workflow runs (e.g. two open PRs).
* Added a `create_test_schema` run-operation and wired it in as the first infra step in both jobs. With schema names now unique per run, the schema can no longer be assumed to already exist from a previous run's leftover state — it must be created explicitly before `stage_file_formats`/`stage_stages`/`stage_table_sources` (which don't create schemas themselves) can use it.

## 1.1.0 - dbt 2.0 (Fusion) Compatibility Fix for enable_tasks

### Bug Fixes
* Fixed `enable_tasks` failing under dbt 2.0 / Fusion with `JinjaError: not a key type: ref not found for package: <pkg>, model: <name>`. The 1.0.7 change routed root/parent task relation resolution through `ref(package_name, name)`, but those task nodes are discovered by walking the graph and are not statically-declared dependencies of the `enable_tasks` operation — Fusion enforces stricter dependency-graph validation than dbt Core and rejects such dynamic `ref()` calls. `snowflake__task.sql` already documented and avoided this exact pattern for its own top-parent lookup; `enable_tasks` now uses the same fix — `api.Relation.create()` built from the current invocation's `target.database` plus the node's own `schema`/`alias` — instead of `ref()`.
* Fixed the same dynamic-`ref()` pattern in `external_access_integration`: `network_rules_refs`, `authentication_secrets_refs`, and `api_authentication_integrations_refs` were resolved with `ref(name)` inside the materialization macro, which is never a statically-declared dependency of the model and is rejected by dbt Fusion for the same reason as `enable_tasks`. Added a `resolve_relation_ref` helper that looks the node up in the graph and builds an `api.Relation.create()` from the current invocation's `target.database` instead. Since removing `ref()` also removes the only mechanism giving dbt build-order awareness of these referenced objects, models using `*_refs` config now need an explicit `-- depends_on: {{ ref('...') }}` comment for each ref to guarantee correct build order (documented and exercised in `test_external_access_integration.sql`).
* Fixed `resolve_relation_ref` assigning `found_node` with a plain `{% set %}` inside a `{% for %}` loop — Jinja for-loops have their own scope, so the assignment never escaped the loop and every lookup fell through to the "not found" compiler error. Switched to a `namespace()` object. Also added an explicit ambiguity check, matching `ref()`'s own precedence: a match in the current model's package always wins over matches in dependency packages, and only a genuine tie within the same precedence tier raises a compiler error instead of silently resolving to whichever node was visited last.
* Fixed `enable_tasks`, `snowflake__task`, and `resolve_relation_ref` all building the Snowflake identifier from a graph node's `name` (its logical/file name) instead of its `alias` (the name it was actually created under). Any task, network rule, or secret using a custom dbt `alias` would have been suspended/resumed/referenced under a nonexistent object name.
* Fixed `enable_tasks`, `snowflake__task`'s top-parent lookup, and `resolve_relation_ref` all hard-coding `target.database` (or the current model's own `database`) for graph nodes that are not statically-declared dependencies. Added a `resolve_node_database` helper: it uses the node's own `database` config when the node explicitly overrides it (detected via `node.unrendered_config`, since `node.database` is always populated whether overridden or not), and otherwise falls back to the current invocation's `target.database` to preserve the 1.0.7 fix for stale cached databases on reused manifests.
* Fixed `enable_tasks`, `snowflake__task`, and `resolve_relation_ref` all building relations with `api.Relation.create()` without a `quote_policy`, silently falling back to the adapter's default quoting instead of the referenced node's own resolved quote policy (`node.config.quoting`). A node created with quoted identifier/database/schema names would otherwise be looked up under the wrong quoting and could resolve to a different or nonexistent object. Consolidated all three call sites into a single `resolve_node_relation` helper that combines `resolve_node_database`, `node.alias`, and `node.config.quoting`.
* Fixed `resolve_relation_ref` raising an ambiguity error for a versioned model (multiple manifest nodes sharing a name via dbt's model-versioning feature) even when one of them is resolvable as the "latest" version, which is what an unversioned `ref('name')` would silently bind to. Only genuinely ambiguous nodes (no resolvable latest version) now raise.
* Closed a coverage gap where `resolve_relation_ref` was never actually executed by either CI job (the only model that used it, `test_external_access_integration`, is excluded from `dbt run` since it needs `ACCOUNTADMIN`). Added `assert_resolve_relation_ref`, a `run-operation` that calls the resolver against the already-built `test_network_rule`/`test_secret` models and asserts on the result — exercising the graph lookup, alias, and database resolution logic at runtime without ever issuing `CREATE EXTERNAL ACCESS INTEGRATION`.

### CI
* Added `integration-tests-fusion` job to `integration-tests.yml`, running the same integration suite against dbt Fusion (2.x, installed via the official dbt Labs installer) alongside the existing dbt Core job. Marked `continue-on-error` for now so it acts as a compatibility signal rather than a merge gate until Fusion coverage is proven stable.
* Fixed the Fusion job's standalone `dbt parse`/`dbt compile` check failing with `Schema '...' does not exist or not authorized` — it ran before the on-run-start hooks created the target schema, and `dbt compile` (unlike dbt Core) eagerly executes `{% call statement(...) fetch_result=True %}` blocks in test files during compilation. Scoped the compile step to `--exclude resource_type:test`.
* Hardened both `--exclude tag:a tag:b`-style model-run steps into two separate `--exclude` flags, removing reliance on undocumented multi-value single-flag parsing that may not be portable between the dbt Core and Fusion CLIs.

## 1.0.7 - Parent Tasks

### Bug Fixes
* Fixed `snowflake_get_task_parent_node` never detecting a parent task for a normal single-level `task_after` chain (a `depends_on.nodes|count > 1` guard silently made the top-parent suspend/resume logic dead code for any task with exactly one dependency, which is the common case). Corrected to `> 0`.
* Fixed `snowflake__task` materialization suspending the top-parent task in the wrong database when the current run's resolved `database` differs from the value cached on the parent's graph node (e.g. a manifest reused across environments). The relation is now built from the current invocation's `database`, which is always fresh, instead of the parent node's own `database` attribute.
* Applied `ref(package_name, name)`-based relation resolution to `enable_tasks` (root and child task suspend/resume), replacing manual `api.Relation.create()` calls built from raw graph node attributes, for the same reason.
* Fixed `enable_tasks`, `enable_alerts`, and `enable_monitorial_monitors` being a no-op when invoked via `dbt run-operation` — exactly how the documented `on-run-end` setup and CI both invoke them. Their `flags.WHICH in ['run', 'build']` guard now also allows `'run-operation'`.

## 1.0.6 - Gitignore & Alignment with Legacy Branch

### Changes
* Added `.cortex/`, `integration_tests/.user.yml`, and `integration_tests/package-lock.yml` to `.gitignore`
* Aligned `snowflake_create_external_table` macro formatting with `hotfix/0.2.12.2` branch

## 1.0.5 - Immutable Table Change Tracking Fix

### Bug Fixes
* Fixed Jinja type error in `immutable_table` materialization when `change_tracking` is enabled. The `| upper` filter was applied directly to a boolean value, causing `"tried to use + operator on unsupported types string and bool"`. Replaced with an explicit conditional (`'TRUE' if ... else 'FALSE'`) to produce valid SQL.

## 1.0.4 - Disable Full Refresh for Source Tables

### New Features
* Added `disable_full_refresh` property for source tables. When set to `true` under `external:`, the table will not be dropped and recreated during `--full-refresh` runs. This protects critical source tables from accidental replacement.

## 1.0.3 - External Table Load Date Fix

### Bug Fixes
* Changed `snowflake_create_external_table` macro to use `metadata$file_last_modified` instead of `current_timestamp` as the column expression for the `load_date` column. Snowflake no longer allows `current_timestamp` as a virtual column expression in external tables.

## 1.0.2 - Data Metric Function Materialization

### New Features
* Added `data_metric_function` materialization for managing Snowflake Data Metric Functions (DMFs) via dbt
* DMFs are used for data quality monitoring — they accept one or more TABLE arguments and return a NUMBER
* Config options: `table_arguments` (required), `is_secure`, `comment`, `override_name`
* Added macro documentation (`data_metric_functions.yml`)
* Added integration test (`test_data_metric_function.sql`)

## 1.0.1 - External Table FQDN Support

### Changes
* Updated `require-dbt-version` minimum from `>=1.3.0` to `>=1.9.0`
* Updated `dbt-snowflake-cortex` (Snowflake Agent Materialization) recommended revision from `1.0.0` to `1.3.0`

### Bug Fixes
* Fixed `snowflake_create_external_table` macro to accept fully qualified names (database.schema.object) for both `location` and `file_format` properties. Previously, the macro always prepended `relation.database`, which produced invalid double-prefixed references when a FQDN was already provided. The macro now detects whether the reference is already fully qualified and only prepends the database when needed.

## 1.0.0 - dbt Fusion Compatibility & Documentation

Major release with dbt Fusion engine compatibility and comprehensive documentation.

### dbt Fusion Compatibility
* Updated `require-dbt-version` to `>=1.3.0, <3.0.0` to support dbt Fusion (2.x)
* Added `config_meta_get` and `config_meta_require` helper macros for cross-engine config access
* Migrated all custom `config.get()` calls to use `config_meta_get` wrapper (checks both top-level and `meta` for backwards compatibility)
* Replaced `builtins.ref()` with standard `ref()` in external access integration materialization
* Replaced `py_current_timestring()` with `modules.datetime.datetime.now().strftime()` (Jinja-native)
* Removed all `default=` keyword arguments from `.get()` calls (Fusion's dict.get() only accepts positional args)
* Removed unused `flags.PRINTER_WIDTH` references
* Removed unused `has_transactional_hooks` / `hooks` variable references

### Bug Fixes
* Fixed `enable_tasks` hook not resuming tasks in correct order for multi-level DAGs — rewritten with bottom-up resume ordering (deepest children first, roots last)
* Fixed `enable_tasks` hook not resuming standalone root tasks (tasks with `schedule` but no children)
* Fixed `enable_tasks` hook duplicating root task suspend/resume when multiple children share the same root
* Fixed stray character in `snowflake_get_task_parent_node` macro (trailing `4` on line 11)
* Fixed `config_meta_get` triggering dbt 1.11.x `CustomKeyInConfigDeprecation` warnings by checking `meta` before falling back to `config.get()`
* Fixed `config_meta_get` triggering parse-time warnings during `dbt run-operation` by guarding the `config.get()` fallback with `{% if execute %}`
* Fixed Jinja expressions in YML doc descriptions being compiled by dbt — wrapped in `{% raw %}` tags
* Fixed `None` (Python) used instead of `none` (Jinja) as default for task timeout config
* Fixed `node.config.enabled_targets` and `node.config.is_serverless` in hook macros not resolving when configs are under `meta` (Fusion style)


### New Features
* Added `node_config_get(node, key, default)` helper macro for reading custom configs from graph node objects in hooks (checks `node.config.meta` first, falls back to `node.config`)
* Added integration test suite with 25 test models covering all materializations
* Added CI pipeline (GitHub Actions) with JWT auth, full-refresh + idempotency runs, and assertion tests
* Added task integration tests covering 3-level DAGs, fan-out patterns, and standalone roots

### Execute Guards
* Added `{% if execute %}` guards to all `run_query()` calls to prevent malformed SQL during Fusion static analysis
* Added `{% if execute %}` guards to all on-run-start/end hook macros that access `graph.nodes` or `graph.sources`
* Added defensive `none` checks on `run_query` result column access

### Hook Improvements
* Extended `flags.WHICH` checks to include `'build'` alongside `'run'` in all hook macros (`enable_tasks`, `enable_alerts`, `enable_monitorial_monitors`, `stage_file_formats`, `stage_stages`, `stage_table_sources`)
* Added `node_config_get` helper for reading custom configs from graph nodes in hooks (checks `meta` with fallback)

### Breaking Changes
* Removed `generic` materialization — incompatible with dbt 1.11.x internal framework. Use `pre-hook`/`post-hook` or `dbt run-operation` for arbitrary DDL instead


### Documentation
* Added macro documentation (YML) for all 15 materializations with config option descriptions
* Added macro documentation for all public hook macros with usage examples
* Added macro documentation for all internal helper macros
* Created YML docs for 8 previously undocumented directories: adapters, external_access_integration, helpers, immutable_tables, materialized-views, network_rule, schema, secret
* Updated README with complete setup guide, quick reference table, Fusion compatibility section, and hooks documentation

## 0.2.12.1 - Stages

* Modified `Stage` materialization to allow for the `create or replace` of a stage

## 0.2.12   - Immutable Hybrid Tables

* Modified `Immutable` materialization to allow for the creation of hybrid tables

## 0.2.11.8 - File Formats

* Fixed issue with file format generation when running as a prehook

## 0.2.11.6 - File Formats

* Fixed create or replace statements for file formats

## 0.2.11.4 - External Tables

* updated `External Table` creation so that file formats and stages originate in the database where the external table should reside

## 0.2.11.3 - File Formats

* added in the ability to specify if `create or replace` or `create if not exists` is used when creating a file format by adding the parameter `create_or_replace` to the `file_format` materialization. Default is `true` which uses `create or replace`

## 0.2.11.2 - Stored Procedures

* removed the `create_or_replace` parameter from the `stored_procedure` materialization as the create or alter doesnt allow for procedure body modifications
* modified the `copy grants` parameter to default to true as this is the most common use case

## 0.2.11.1 - Stored Procedures

* added in the ability to include `copy grants` when creating or replacing a stored procedure by adding the parameter `include_copy_grants` to the `stored_procedure` materialization
* added in the ability to specify if `create or replace` or `create or alter` is used when creating a stored procedure by adding the parameter `create_or_replace` to the `stored_procedure` materialization. Default is `true` which uses `create or replace`

## 0.2.11

* Bug fix for `materialized_view` macro to ensure that the correct SQL statements are generated for applying clustering and enabling automatic clustering
* Renamed `materialized_view` to `snowflake_materialized_view` to cater for `SnowflakeRelationType` issues discovered
* Addition of `snowflake__alter_column_comment` macro which overrides the default column comment behavior for Snowflake and takes into account materialized views
* Addition of `snowflake__alter_relation_comment` macro which overrides the default relation comment behavior for Snowflake and takes into account materialized views

## 0.2.10.2

* Bug fix for `stored_procedure` materialization to ensure that the parameters are correctly set up when no parameters are passed in

## 0.2.10.1

* Bug fix for `immutable_table` materialization to ensure that the table is created when moving from an incremental model to a table model

## 0.2.10

* Modified `immutable_table` to allow transient tables to be created, allow change tracking to be enabled and allow for the setting of the retention period
* Removed the `enable_task_dependants` macro as it is now part of the `dbt-snowflake-dataops-utils` package

## 0.2.9.3

* Bug fix for `immutable_table` materialization to ensure that the table is created when moving from an incremental model to a table model
* Bug fix for `immutable_table` materialization to ensure that the docs are correctly set up for the table

## 0.2.9.2 - User Defined Functions

* Bug fix for `udf` materialization to cater for no imports being passed in even if an empty array is passed in

## 0.2.9.1 - Dependant Tasks

* fixed up enable task dependants to ensure they only run if being executed
* fixed table staging to ensure they only run if being executed

## 0.2.9 - Immutable table

* Added new materialization for `immutable_table` to create a table that is immutable but is part of the dbt flow

## 0.2.8.3 - Task Dependants

* Bug fix for `enable_task_dependants`

## 0.2.8.2 - Task Dependants

* Added `enable_task_dependants` macro to allow for the enabling of dependant tasks

## 0.2.8.1 - Profile Targets

* Added in the ability to set the profile targets for the materializations `stages`, `file_format`, `tables`


## 0.2.8 - Secrets, Network Rules & UDF's

Addition of the materializations:

* Added `Network Rule` Materalization
* Added `Secret` Materalization
* Added `External Network Integration` Materalization
* Modified `User Defined Function` Materalization to take into account python, sql, javascript and java
* Modified `Stored Procedure` Materalization to take into account execute as permissions
* Modified source table creation to auto-create the schema if necessary
* Modified source table creation to specify if dbt is to maintain tables or not
* Modified `Stream` Materalization to take into account the `source_database` parameter correctly or use a variable for the `source_database_base` in association with a target name

## 0.2.7.6
* Task: Bug fix for utilising dependant tasks
* Materialized View: Removed the check against dropping if its a view

## 0.2.7.5
* Monitorial: Bug fix for deploying message type with models

## 0.2.7.4
Allow the use to specify a database for the object for the stream

## 0.2.7.3

* Added in the ability to add `external_access_integrations` to user defined functions
* Added in the ability to add `secrets` to user defined functions

## 0.2.7.2

* Added in ability to set the timeout seconds for the task (`timeout`)
* Added in ability to set the suspend task after number of failures (`suspend_after_number_of_failures`)

## 0.2.7.1

* Update defaults for monitorial
* Fixed spelling issues for deployment

## 0.2.7

* Modified Monitorial Alert Object with updated fields

## 0.2.7.1

* Update defaults for monitorial
* Fixed spelling issues for deployment

## 0.2.7

* Modified Monitorial Alert Object with updated fields

## 0.2.7

* Monitorial: Email Alert Updates
* Added in ability to set the timeout seconds for the task (timeout)
* Added in ability to set the suspend task after number of failures (suspend_after_number_of_failures)
* Added in the ability to add external_access_integrations to user defined functions
* Added in the ability to add secrets to user defined functions

## 0.2.6

* Modified alert materialisation to be just the Snowflake Alert Object
* Added a new materialisation for Snowflake Monitorial Alerts

## 0.2.5

* Update of Alert statement to work with Monitorial Monitors Repository so a macro can defind the Execute Immediate statement instead of in config

## 0.2.4

* Update of materialization for Snowflake Alerts to work with monitorial
* Updated Task materialization to allow enabling/disabling of tasks in different environments based on enabled_targets
* Updated creation of tables, file_format and stage in different environments based on enabled_targets
* Fixed naming of packages

## 0.2.1

* Addition of materialization for Snowflake Alerts
* Updated Task materialization to allow enabling/disabling of tasks in different environments

## 0.2.0

* Upgraded project to be compatible with dbt v1.3

## 0.1.3

* Addition of Materialized Views
* Snowpipe - auto generated column for data is now payload instead of value

## 0.1.2.4

* Snowpipe Modifications to allow for raw tables in spearate database

## 0.1.2

* Addition of the pre-hooks

* stages

## 0.1.1

* Addition of User Defined Functions materizations

## 0.1.0

Addition of the materializations:

* File Formats
* Stages
* Stored Procedures
* Tasks
* Streams
* Generic

Addition of the pre-hooks

* source tables
