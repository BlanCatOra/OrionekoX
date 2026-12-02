import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import ox_native_profiles as profiles


class CodexProfileTest(unittest.TestCase):
    def test_python_310_parser_reads_provider_overrides_without_loading_other_settings(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "review.config.toml"
            path.write_text(
                'model = "fixture-model"\nmodel_provider = "fixture"\n'
                'model_reasoning_effort = "high"\napproval_policy = "on-request"\n'
                '[model_providers.fixture]\nname = "Fixture"\nwire_api = "responses"\n'
                'env_key = "FIXTURE_TOKEN"\n'
                '[model_providers.fixture.http_headers]\nX-Purpose = "review"\n',
                encoding="utf-8",
            )
            profiles.toml_reader.cache_clear()
            self.addCleanup(profiles.toml_reader.cache_clear)
            with patch.dict(sys.modules, {"tomllib": None}):
                self.assertEqual(profiles.toml_reader().__name__, "_ox_tomli")
                result = profiles.codex_provider_overrides(path)
            self.assertEqual(result, {
                "model": "fixture-model", "model_provider": "fixture",
                "model_reasoning_effort": "high", "model_providers": {
                    "fixture": {"name": "Fixture", "wire_api": "responses", "env_key": "FIXTURE_TOKEN",
                                "http_headers": {"X-Purpose": "review"}},
                },
            })
