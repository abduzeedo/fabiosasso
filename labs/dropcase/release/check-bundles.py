"""Compare the packaged resources in an iOS .app folder and an Android .aab."""
import gzip
import plistlib
import sys
from pathlib import Path
from zipfile import ZipFile

ios, android = map(Path, sys.argv[1:])
root = Path(__file__).resolve().parent.parent
with ZipFile(android) as archive:
    def asset(name):
        return archive.read('base/assets/' + name)

    for name in ['dropcase-privacy.txt', 'words.txt', 'dictionary-credits.txt', 'ranking.json',
                 'wordnet-LICENSE.txt', 'words-LICENSE.txt', 'anton-LICENSE.txt',
                 'barlow-semi-condensed-LICENSE.txt', 'fredoka-LICENSE.txt', 'guide.json']:
        source = root / 'assets' / name
        if not source.exists():
            source = root / 'ios/Resources' / name
        assert (ios / name).read_bytes() == asset(name) == source.read_bytes(), name
    # AAPT expands .gz files and removes the extension.
    assert gzip.decompress((ios / 'glossary.gz').read_bytes()) == asset('glossary')
    assert asset('glossary') == gzip.decompress((root / 'assets/glossary.gz').read_bytes())
    for cue in ['move', 'flip', 'pop', 'land', 'score']:
        name = cue + '.wav'
        assert (ios / name).read_bytes() == asset('cues/' + name) == (root / 'assets/cues' / name).read_bytes(), name
    assert b'Android NDK notices' in asset('runtime-notices.txt')
    assert not any(n.endswith('.xcprivacy') for n in archive.namelist())
assert set(plistlib.loads((ios / 'Info.plist').read_bytes())['UIDeviceFamily']) == {1, 2}
assert plistlib.loads((ios / 'PrivacyInfo.xcprivacy').read_bytes()) == plistlib.loads(
    (root / 'ios/Resources/PrivacyInfo.xcprivacy').read_bytes())
print('Passed native resource parity, game data, privacy and notices checks.')
