"""Create the signing certificate with macOS's own openssl; never touch a real keychain."""
import os
import pathlib
import subprocess
import tempfile
import unittest

REPO = pathlib.Path(__file__).resolve().parents[2]


class MakeCertTests(unittest.TestCase):
    def test_certificate_is_made_with_the_openssl_macos_ships(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            security = root / 'security'
            security.write_text(f'''#!/bin/sh
case "$1" in
  find-identity) test -f "{root}/trusted" && echo '1) fixture "Feedback Recorder Dev"'; exit 0 ;;
  find-certificate) exit 1 ;;
  import) cp "$2" "{root}/imported.p12" ;;
  add-trusted-cert) touch "{root}/trusted" ;;
esac
''')
            security.chmod(0o755)
            env = dict(os.environ, PATH=f'{root}:/usr/bin:/bin', HOME=str(root))
            result = subprocess.run(['/bin/zsh', str(REPO / 'scripts/make-cert.sh')], env=env,
                                    capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("created identity 'Feedback Recorder Dev'", result.stdout)
            certificate = subprocess.run(
                ['/usr/bin/openssl', 'pkcs12', '-in', str(root / 'imported.p12'), '-passin', 'pass:temp', '-nokeys'],
                capture_output=True, text=True)
            self.assertIn('BEGIN CERTIFICATE', certificate.stdout)


if __name__ == '__main__':
    unittest.main()
