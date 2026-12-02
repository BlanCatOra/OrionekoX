import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest import mock

import ox_native_profiles as profiles


class OpencodeProfilesTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="ox-opencode-profiles-")))
        self.work = self.root / "project" / "package"
        self.work.mkdir(parents=True)
        self.config_dir = self.root / "settings"
        self.system_dir = self.root / "system"
        self.environ = {"XDG_CONFIG_HOME": str(self.config_dir)}
        self.enterContext(mock.patch.object(profiles, "_opencode_system_directory", return_value=self.system_dir))

    def write_config(self, path, config):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(config), encoding="utf-8")
        return path

    def load_profile(self, path, inherited="", **environment):
        return json.loads(profiles.opencode_overrides(path, inherited, cwd=self.work,
                                                      environ=self.environ | environment))

    def profile(self, name="selected", options=None):
        return self.write_config(self.root / "named" / (name + ".json"), {
            "provider": {"route": {"options": options or {"baseURL": "https://selected.example/v1"}}},
            "model": "route/fixture-model",
        })

    def test_rejects_conflicting_native_connections_without_disclosing_values(self):
        selected = self.profile()
        cases = [
            (self.work.parent / "opencode.json", "项目", {"provider": {"route": {
                "options": {"apiKey": "fixture-private-value"},
            }}}),
            (self.work / ".opencode" / "opencode.jsonc", "项目", {"provider": {"route": {
                "options": {"headers": {"X-Account": "fixture-private-value"}},
            }}}),
            (self.config_dir / "opencode" / "opencode.jsonc", "全局", {"providers": {"route": {
                "headers": {"X-Account": "fixture-private-value"},
            }}}),
            (self.system_dir / "opencode.json", "系统", {"providers": {"route": {
                "models": {"fixture-model": {"settings": {"apiKey": "fixture-private-value"}}},
            }}}),
        ]
        for path, source, config in cases:
            with self.subTest(source=source, filename=path.name):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("// Native config\n" + json.dumps(config)[:-1] + ",}", encoding="utf-8")
                try:
                    with self.assertRaisesRegex(ValueError, f"{source} OpenCode 配置") as error:
                        self.load_profile(selected)
                    self.assertIn("使用独立的 Provider ID", str(error.exception))
                    self.assertNotIn("fixture-private-value", str(error.exception))
                    self.assertNotIn("X-Account", str(error.exception))
                finally:
                    path.unlink()

    def test_uses_the_config_directory_and_project_switch_from_the_child_environment(self):
        selected = self.profile()
        conflict = {"providers": {"route": {"env": ["FIXTURE_API_KEY"]}}}
        self.write_config(self.work / "opencode.json", conflict)
        custom = self.write_config(self.work / "global" / "opencode.jsonc", conflict)
        with self.assertRaisesRegex(ValueError, "全局 OpenCode 配置"):
            self.load_profile(selected, OPENCODE_CONFIG_DIR="global", OPENCODE_DISABLE_PROJECT_CONFIG="1")
        self.assertEqual(self.load_profile(selected, OPENCODE_DISABLE_PROJECT_CONFIG="TRUE")["model"],
                         "route/fixture-model")
        with self.assertRaisesRegex(ValueError, "项目 OpenCode 配置"):
            self.load_profile(selected, OPENCODE_CONFIG_PROJECT_DISABLE="false", OPENCODE_DISABLE_PROJECT_CONFIG="true")
        self.write_config(custom, {})
        self.write_config(self.config_dir / "opencode" / "opencode.json", conflict)
        actual = self.load_profile(selected, OPENCODE_CONFIG_DIR="global", OPENCODE_CONFIG_PROJECT_DISABLE="1")
        self.assertEqual(actual["model"], "route/fixture-model")

    def test_empty_or_null_headers_do_not_waive_a_native_conflict(self):
        self.write_config(self.work / "opencode.json", {"providers": {"route": {
            "headers": {"X-Account": "fixture-private-value"},
        }}})
        for headers in (None, {}):
            with self.subTest(headers=headers):
                path = self.profile(options={"baseURL": "https://selected.example/v1", "headers": headers})
                with self.assertRaisesRegex(ValueError, "项目 OpenCode 配置"):
                    self.load_profile(path)

    def test_replaces_inline_provider_aliases_and_retains_other_configuration(self):
        selected = self.write_config(self.root / "named" / "native.json", {
            "providers": {"azure": {"settings": {"baseURL": "https://selected.example/v1"}}},
            "model": "azure/fixture-model",
            "instructions": ["profile-only.md"],
        })
        inherited = json.dumps({
            "provider": {"azure-cognitive-services": {"options": {"apiKey": "fixture-previous"}},
                         "legacy": {"name": "Legacy"}},
            "providers": {"azure": {"headers": {"X-Account": "fixture-previous"}},
                          "other": {"name": "Other"}},
            "instructions": ["project.md"],
            "plugins": ["fixture-plugin"],
        })
        actual = self.load_profile(selected, inherited)
        self.assertEqual(actual["provider"], {"legacy": {"name": "Legacy"}})
        self.assertEqual(actual["providers"], {
            "azure": {"settings": {"baseURL": "https://selected.example/v1"}},
            "other": {"name": "Other"},
        })
        self.assertEqual(actual["instructions"], ["project.md"])
        self.assertEqual(actual["plugins"], ["fixture-plugin"])

    def test_distinct_native_providers_allow_switching_between_files(self):
        first = self.profile("first", {"baseURL": "https://first.example/v1", "apiKey": "{file:./first-key}"})
        second = self.profile("second", {"baseURL": "https://second.example/v1", "apiKey": "{env:FIXTURE_KEY}"})
        self.write_config(self.work / "opencode.jsonc", {"providers": {
            "default": {"settings": {"baseURL": "https://native.example/v1"}},
            "route": {"name": "Route display name"},
        }})
        first_options = self.load_profile(first)["provider"]["route"]["options"]
        second_options = self.load_profile(second)["provider"]["route"]["options"]
        self.assertEqual(first_options, {"baseURL": "https://first.example/v1",
                                         "apiKey": "{file:" + (first.parent / "first-key").as_posix() + "}"})
        self.assertEqual(second_options, {"baseURL": "https://second.example/v1", "apiKey": "{env:FIXTURE_KEY}"})
        self.assertEqual(self.load_profile(first)["provider"]["route"]["options"], first_options)

    def test_legacy_provider_id_can_conflict_with_native_id(self):
        selected = self.write_config(self.root / "named" / "selected.json", {
            "providers": {"google-vertex": {"settings": {"baseURL": "https://selected.example/v1"}}},
        })
        self.write_config(self.work / "opencode.json", {"provider": {"google-vertex-anthropic": {
            "options": {"apiKey": "fixture-previous"},
        }}})
        with self.assertRaisesRegex(ValueError, "项目 OpenCode 配置"):
            self.load_profile(selected)

    def test_reports_the_linux_environment_entry_limit(self):
        selected = self.profile(options={"apiKey": "值" * 45000})
        with mock.patch.object(profiles.sys, "platform", "linux"), mock.patch.object(os, "sysconf", create=True,
                side_effect={"SC_PAGE_SIZE": 4096, "SC_ARG_MAX": 2097152}.__getitem__):
            with self.assertRaisesRegex(ValueError, "环境变量长度上限"):
                self.load_profile(selected)

    def test_reports_the_windows_utf16_environment_entry_limit(self):
        with mock.patch.object(profiles.sys, "platform", "win32"):
            profiles._check_opencode_inline_size("🙂" * 16000, self.work, self.environ)
            with self.assertRaisesRegex(ValueError, "环境变量长度上限"):
                profiles._check_opencode_inline_size("🙂" * 17000, self.work, self.environ)

    def test_reports_the_macos_combined_environment_limit(self):
        with mock.patch.object(profiles.sys, "platform", "darwin"), mock.patch.object(os, "sysconf", create=True,
                return_value=262144):
            with self.assertRaisesRegex(ValueError, "环境变量长度上限"):
                profiles._check_opencode_inline_size("a" * 100000, self.work, {"OTHER": "b" * 170000})


if __name__ == "__main__":
    unittest.main()
