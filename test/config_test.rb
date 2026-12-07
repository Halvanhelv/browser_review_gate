require "test_helper"

module BrowserReviewGate
  class ConfigTest < Minitest::Test
    def test_defaults_need_no_file
      config = Config.new

      assert_empty config.environments
      assert_nil config.environment
      assert_equal 12, config.scenarios["max_count"]
      assert config.gate["block_on_failure"]
      refute config.gate["require_evidence"]
    end

    def test_environments_are_named_and_one_is_the_default
      config = Config.new("environments" => { "local" => { "url" => "http://localhost:3000", "healthcheck" => "/up" },
                                              "staging" => { "url" => "https://staging.example.com" } },
                          "verification" => { "environment" => "staging" })

      assert_equal "staging", config.environment["name"]
      assert_equal "http://localhost:3000", config.environment("local")["url"]
      assert_raises(Error) { config.environment("production") }
      assert_equal "local", Config.new("environments" => { "local" => { "url" => "http://localhost:3000" } }).environment["name"]
    end

    def test_url_takes_the_port_from_the_environment_or_an_env_file
      settings = { "url" => "https://app.localhost:${APP_PORT:-4000}", "healthcheck" => "https://app.localhost:${APP_PORT:-4000}/up" }
      config = ->(extra = {}, root = Dir.pwd) { Config.new({ "environments" => { "local" => settings.merge(extra) } }, root).environment }

      with_env("APP_PORT" => nil) do
        assert_equal "https://app.localhost:4000", config.call["url"]
        Dir.mktmpdir do |dir|
          File.write(File.join(dir, "app.env"), "APP_PORT=4007\nOTHER=x\n")
          Dir.chdir(dir) do
            assert_equal "https://app.localhost:4007", config.call("env_file" => "app.env")["url"]
            assert_equal "https://app.localhost:4007/up", config.call("env_file" => "app.env")["healthcheck"]
            assert_equal "https://app.localhost:4000", config.call("env_file" => "missing.env")["url"]
          end
          assert_equal "https://app.localhost:4007", config.call({ "env_file" => "app.env" }, dir)["url"]
        end
      end
      with_env("APP_PORT" => "4009") { assert_equal "https://app.localhost:4009", config.call["url"] }
    end

    def test_a_missing_variable_fails_only_the_environment_that_uses_it
      config = Config.new("environments" => { "local" => { "url" => "https://app.localhost:${NOT_SET_ANYWHERE}" },
                                              "staging" => { "url" => "https://staging.example.com" } })

      assert_equal "https://staging.example.com", config.environment("staging")["url"]
      error = assert_raises(Error) { config.environment("local") }
      assert_match "uses ${NOT_SET_ANYWHERE}, which is empty or not set", error.message
    end

    def test_env_file_values_are_read_as_dotenv_writes_them_and_limited_to_a_host_or_port
      Dir.mktmpdir do |dir|
        settings = ->(file) { { "environments" => { "local" => { "url" => "https://${HOST:-app.localhost}:${APP_PORT:-4000}", "env_file" => file } } } }
        url = ->(text) { File.write(File.join(dir, "app.env"), text); Config.new(settings.call("app.env"), dir).environment["url"] }

        with_env("APP_PORT" => nil, "HOST" => nil) do
          assert_equal "https://app.localhost:4002", url.call("# ports\nAPP_PORT=4002 # the worktree's\n")
          assert_equal "https://app.localhost:4003", url.call("APP_PORT='4003'\n")
          assert_equal "https://app.localhost:4004", url.call("export APP_PORT=\"4004\"\n")
          assert_raises(Error) { url.call("HOST=evil.example/x?\n") }
          error = assert_raises(Error) { Config.new(settings.call("../outside.env"), dir).environment }
          assert_match "must stay inside the repository", error.message
        end
      end
    end

    def with_env(values)
      before = values.keys.to_h { |name| [ name, ENV[name] ] }
      values.each { |name, value| ENV[name] = value }
      yield
    ensure
      before.each { |name, value| ENV[name] = value }
    end

    def test_rejects_what_it_would_otherwise_ignore
      [ { "url" => "http://localhost:3000" },
        { "environments" => { "Local" => { "url" => "http://x" } } },
        { "environments" => { "local" => { "url" => "ftp://x" } } },
        { "environments" => { "local" => { "url" => "http://user:pass@x" } } },
        { "environments" => { "local" => { "healthcheck" => "up" } } },
        { "environments" => { "local" => { "password" => "x" } } },
        { "verification" => { "environment" => "missing" } },
        { "verification" => { "timeout" => 300 } },
        { "verification" => { "fail_on_console_errors" => "yes" } },
        { "evidence" => { "screenshots" => "sometimes" } },
        { "evidence" => { "retention_days" => 0 } },
        { "evidence" => { "link_hosts" => [ "https://bucket.example.com" ] } },
        { "scenarios" => { "max_count" => 31 } },
        { "scenarios" => { "mandatory" => [ { "id" => "has space", "name" => "x" } ] } },
        { "scenarios" => { "mandatory" => [ { "id" => "A", "name" => "x", "run_as" => "root" } ] } },
        { "scenarios" => { "matrix" => { "role" => [] } } },
        { "gate" => { "require_evidence" => 1 } } ].each do |data|
        assert_raises(Error, data.inspect) { Config.new(data) }
      end
    end

    def test_settings_from_0_2_say_where_the_keys_went
      error = assert_raises(Error) { Config.new("url" => "http://localhost:3000", "sign_in" => "seed") }
      assert_includes error.message, "moved under environments.local"
    end

    def test_mandatory_scenarios_follow_paths_and_expand_over_the_matrix
      config = Config.new("scenarios" => {
        "matrix" => { "role" => %w[admin member], "viewport" => %w[desktop mobile] },
        "mandatory" => [ { "id" => "SIGN-IN", "name" => "Sign in", "paths" => [ "app/views/sessions/**" ], "matrix" => true },
                         { "id" => "HOME", "name" => "Open the home page" } ]
      })

      assert_equal [ "HOME" ], config.mandatory_scenarios([ "app/models/user.rb" ]).map { |scenario| scenario["id"] }
      ids = config.mandatory_scenarios([ "app/views/sessions/new.html.erb" ]).map { |scenario| scenario["id"] }
      assert_equal %w[SIGN-IN.admin.desktop SIGN-IN.admin.mobile SIGN-IN.member.desktop SIGN-IN.member.mobile HOME], ids
      assert_includes config.mandatory_scenarios([ "app/views/sessions/new.html.erb" ]).first["name"], "role admin, viewport desktop"
    end

    def test_the_matrix_cannot_grow_without_bound
      matrix = { "a" => %w[a1 a2 a3], "b" => %w[b1 b2 b3], "c" => %w[c1 c2 c3] }
      mandatory = [ { "id" => "X", "name" => "x", "matrix" => true } ]

      error = assert_raises(Error) { Config.new("scenarios" => { "matrix" => matrix, "mandatory" => mandatory }) }
      assert_includes error.message, "27 mandatory cases"
    end

    def test_local_commands_read_the_settings_of_the_default_branch
      shell = Object.new
      def shell.call(*argv) = argv.last.start_with?("origin/HEAD:") ? "environments:\n  local:\n    url: http://localhost:3000\n" : raise(Error, "no")
      config, source = Config.load_trusted(Dir.mktmpdir, shell: shell)

      assert_equal "origin/HEAD", source
      assert_equal "http://localhost:3000", config.environment["url"]

      failing = Object.new
      def failing.call(*) = raise(Error, "no remote")
      assert_equal "working tree", Config.load_trusted(Dir.mktmpdir, shell: failing).last
    end

    def test_the_generated_settings_file_is_valid
      root = Dir.mktmpdir
      Installer.new(root: root, log: StringIO.new, agents: [ "codex" ]).install

      config = Config.load(root)
      assert_equal "local", config.environment["name"]
      assert_equal "on_failure", config.evidence["screenshots"]
    end
  end
end
