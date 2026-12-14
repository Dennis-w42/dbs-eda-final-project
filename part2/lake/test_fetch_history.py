"""Exercise the normal fetch path twice on identical bytes, without internet access."""
from datetime import datetime
from hashlib import sha256
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import build_lake


def main():
    original = (build_lake.ROOT / 'raw/niddk/risk_factors_type2.html').read_bytes()
    with TemporaryDirectory() as temp:
        root = Path(temp)
        source = root / 'fixture.html'
        destination = root / 'raw/niddk/risk_factors_type2.html'
        source.write_bytes(original)
        with patch.object(build_lake, 'ROOT', root):
            def acquire():
                build_lake.fetch(source.as_uri(), destination, 'unstructured-original')

            acquire()
            acquire()
            changed = original + b'\n<!-- synthetic revision -->\n'
            source.write_bytes(changed)
            acquire()
            source.write_bytes(b'short response')
            try:
                acquire()
            except ValueError as exc:
                assert 'small response' in str(exc)
            else:
                raise AssertionError('A rejected response was accepted')

        paths = list((root / 'captures').glob('*.json'))
        records = [json.loads(path.read_text()) for path in paths]
        assert len(records) == len({r['event_key'] for r in records}) == 3
        assert all(r['event_key'] == path.stem for r, path in zip(records, paths))
        assert all(r['manifest_asset_key'] == 'risk_factors_type2_unstructured-original'
                   and r['source_uri'] == source.as_uri()
                   and r['relative_path'] == 'raw/niddk/risk_factors_type2.html'
                   and datetime.fromisoformat(r['captured_at']).utcoffset().total_seconds() == 0 for r in records)
        payloads = sorted((r['observed_sha256'], r['byte_size']) for r in records)
        assert payloads == sorted((sha256(blob).hexdigest(), len(blob)) for blob in (original, original, changed))
        assert destination.read_bytes() == changed
    print('PASS: repeated downloads kept two event IDs for identical bytes; changed bytes and rejected responses handled correctly')


if __name__ == '__main__':
    main()
