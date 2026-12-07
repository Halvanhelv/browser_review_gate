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

    def test_env_file_values_are_read_as_dotenv_writes_them_and_may_only_be_ports
      Dir.mktmpdir do |dir|
        settings = ->(file) { { "environments" => { "local" => { "url" => "https://${HOST:-app.localhost}:${APP_PORT:-4000}", "env_file" => file } } } }
        url = ->(text) { File.write(File.join(dir, "app.env"), text); Config.new(settings.call("app.env"), dir).environment["url"] }

        with_env("APP_PORT" => nil, "HOST" => nil) do
          assert_equal "https://app.localhost:4002", url.call("# ports\nAPP_PORT=4002 # the worktree's\n")
          assert_equal "https://app.localhost:4003", url.call("APP_PORT='4003'\n")
          assert_equal "https://app.localhost:4004", url.call("export APP_PORT=\"4004\" # quoted\n")
          assert_equal "https://app.localhost:4011", url.call("APP_PORT = 4011\n")
          assert_equal "https://app.localhost:4200", url.call("APP_PORT='4200'#c\n")
          assert_equal "https://app.localhost:4201", url.call("APP_PORT=4201#c\n")
          assert_equal "https://app.localhost:4002", url.call("APP_PORT=abc\nAPP_PORT=4002\n")
          assert_equal "https://app.localhost:4005", url.call("DATABASE_URL=postgres://u:p@db/x\nQ='a b'\nAPP_PORT=4005\n")
          error = assert_raises(Error) { url.call("HOST=evil.example\n") }
          assert_match "not a port number", error.message
          error = assert_raises(Error) { Config.new(settings.call("../outside.env"), dir).environment }
          assert_match "a path inside the repository", error.message
        end
        with_env("APP_PORT" => "", "HOST" => nil) { assert_equal "https://app.localhost:4006", url.call("APP_PORT=4006\n") }
        with_env("APP_PORT" => "4008", "HOST" => nil) do
          assert_equal "https://app.localhost:4008", url.call("APP_PORT=${OTHER}\n")
        end
        with_env("APP_PORT" => "4008", "HOST" => "app.localhost") do
          assert_equal "https://app.localhost:4008", url.call("A\0P\0".b), "set variables never read the file"
        end
        with_env("APP_PORT" => nil, "HOST" => nil) do
          error = assert_raises(Error) { Config.new(settings.call("~nosuchuser-x/a.env"), dir).environment }
          assert_match "a path inside the repository", error.message
        end
        with_env("APP_PORT" => nil, "HOST" => nil) do
          assert_equal "https://app.localhost:4009", url.call("# caf\xE9\nAPP_PORT=4009\n".b)
          assert_equal "https://app.localhost:4010", url.call("\xEF\xBB\xBFAPP_PORT=4010\n".b)
          assert_equal "https://app.localhost:4000", url.call("APP_PORT=\n")
          assert_raises(Error) { url.call("APP_PORT=99999\n") }
          assert_raises(Error) { url.call("A\0P\0P\0=\0".b) }
        end
      end
    end

    def test_env_file_may_not_be_a_link_out_of_the_repository
      Dir.mktmpdir do |outside|
        File.write(File.join(outside, "app.env"), "APP_PORT=7777\n")
        Dir.mktmpdir do |dir|
          File.symlink(File.join(outside, "app.env"), File.join(dir, "link.env"))
          config = Config.new({ "environments" => { "local" => { "url" => "https://app.localhost:${APP_PORT:-4000}", "env_file" => "link.env" } } }, dir)

          with_env("APP_PORT" => nil) { assert_match "must stay inside the repository", assert_raises(Error) { config.environment }.message }
        end
      end
    end

    def test_an_env_file_that_cannot_be_read_fails_only_its_environment
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "app.env"), "APP_PORT=4001\n")
        File.chmod(0, File.join(dir, "app.env"))
        skip "running as root reads any file" if File.readable?(File.join(dir, "app.env"))
        config = with_env("APP_PORT" => nil) do
          Config.new({ "environments" => { "local" => { "url" => "https://app.localhost:${APP_PORT:-4000}", "env_file" => "app.env" },
                                           "staging" => { "url" => "https://staging.example.com" } } }, dir)
        end

        assert_match "cannot read app.env", assert_raises(Error) { config.environment("local") }.message
        assert_equal "https://staging.example.com", config.environment("staging")["url"]
      end
    end

    def test_a_leftover_serve_command_says_it_was_removed
      error = assert_raises(Error) { Config.new("environments" => { "local" => { "url" => "http://x", "serve_command" => "bin/dev" } }) }
      assert_match "serve_command was removed in 0.5.8", error.message
    end

    def test_a_variable_that_gives_no_valid_url_fails_only_its_environment
      with_env("BAD_HOST" => "a b") do
        config = Config.new("environments" => { "local" => { "url" => "https://${BAD_HOST}:4000" },
                                                "staging" => { "url" => "https://staging.example.com" } })

        assert_equal "https://staging.example.com", config.environment("staging")["url"]
        assert_raises(Unresolved) { config.environment("local") }
      end
      assert_raises(Error) { Config.new("environments" => { "local" => { "url" => "ftp://x" } }) }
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

    # A fake git: `remotes`, whether origin/HEAD resolves, and the default branch's settings (nil: no file).
    def git_with(remotes: "origin\n", head: true, settings: "environments:\n  local:\n    url: http://localhost:3000\n")
      Object.new.tap do |shell|
        shell.define_singleton_method(:call) do |*argv|
          case argv[3]
          when "remote" then remotes
          when "show-ref" then head ? "abc\n" : raise(Error, "git show-ref failed")
          when "ls-tree" then settings ? "#{Config::PATH}\n" : ""
          when "show" then settings
          end
        end
      end
    end

    def test_local_commands_read_the_settings_of_the_default_branch
      config, source = Config.load_trusted(Dir.mktmpdir, shell: git_with)

      assert_equal "origin/HEAD", source
      assert_equal "http://localhost:3000", config.environment["url"]
      assert_equal "working tree", Config.load_trusted(Dir.mktmpdir, shell: git_with(remotes: "")).last
      assert_equal "working tree", Config.load_trusted(Dir.mktmpdir, shell: git_with(settings: nil)).last
    end

    def test_a_local_branch_named_origin_head_does_not_replace_the_default_branch_settings
      remote = Dir.mktmpdir
      git = ->(dir, *args) { system("git", "-C", dir, "-c", "core.hooksPath=/dev/null", *args, exception: true, out: File::NULL, err: File::NULL) }
      write = ->(dir, url) { FileUtils.mkdir_p(File.join(dir, ".github")); File.write(File.join(dir, Config::PATH), "environments:\n  local:\n    url: #{url}\n") }
      git.call(remote, "init", "-q", "-b", "main")
      write.call(remote, "http://localhost:3000")
      git.call(remote, "add", "-A")
      git.call(remote, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-qm", "settings")
      clone = File.join(Dir.mktmpdir, "clone")
      system("git", "clone", "-q", remote, clone, exception: true)
      git.call(clone, "checkout", "-q", "-b", "origin/HEAD")
      write.call(clone, "http://attacker.example")
      git.call(clone, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-qam", "redirect")

      assert_equal "http://localhost:3000", Config.load_trusted(clone).first.environment["url"]

      git.call(clone, "remote", "set-head", "origin", "-d")
      git.call(clone, "update-ref", "refs/tags/refs/remotes/origin/HEAD", "HEAD")
      assert_match "origin/HEAD is not set", assert_raises(Error) { Config.load_trusted(clone) }.message
    end

    def test_a_broken_environment_fails_at_load_even_when_its_url_has_a_variable
      assert_raises(Error) { Config.parse("environments:\n  local:\n    url: \"http://h:${P:-1}\"\n    healthcheck: 5\n") }
      assert_raises(Error) { Config.parse("environments:\n  local:\n    url: \"http://h:${P:-1}\"\n    healthcheck: up\n") }
      whole = Config.parse("environments:\n  local:\n    url: \"${BASE_URL:-http://localhost:3000}\"\n")
      assert_equal "http://localhost:3000", whole.environment["url"]
    end

    def test_an_env_file_that_is_not_a_file_inside_the_repository_is_an_error
      [ "[a, b]", "../../etc/passwd", "/etc/hosts", "~/app.env", "\"a\\0b\"", "../r/x.env", "a/../../r/x.env", "." ].each do |file|
        error = assert_raises(Error) { Config.parse("environments:\n  local:\n    url: http://localhost:3000\n    env_file: #{file}\n") }
        assert_match "env_file must be a path inside the repository", error.message
      end
      root = Dir.mktmpdir
      FileUtils.mkdir_p(File.join(root, "tmp"))
      config = Config.parse("environments:\n  local:\n    url: http://localhost:${PORT}\n    env_file: tmp\n", root: root)
      assert_match "tmp is not a file", config.environments.dig("local", "unresolved")
      File.write(File.join(root, "..env"), "PORT=4321\n")
      dotted = Config.parse("environments:\n  local:\n    url: http://localhost:${PORT}\n    env_file: ..env\n", root: root)
      assert_equal "http://localhost:4321", with_env("PORT" => nil) { dotted.environment["url"] }
    end

    def test_a_pull_request_never_gets_its_own_settings_trusted_by_breaking_the_default_branch
      assert_match "git remote set-head origin --auto", assert_raises(Error) { Config.load_trusted(Dir.mktmpdir, shell: git_with(head: false)) }.message
      stale = git_with(settings: "environments:\n  local:\n    url: http://x\n    serve_command: bin/dev\n")
      assert_match "serve_command was removed", assert_raises(Error) { Config.load_trusted(Dir.mktmpdir, shell: stale) }.message
      assert_match "must be a mapping", assert_raises(Error) { Config.load_trusted(Dir.mktmpdir, shell: git_with(settings: "- a\n")) }.message
      assert_equal "origin/HEAD", Config.load_trusted(Dir.mktmpdir, shell: git_with(settings: "# every key is optional\n---\n")).last
      assert_match "must be a mapping", assert_raises(Error) { Config.parse("false\n") }.message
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
