/// Release guard: verifies that a package release tag, the package's
/// `pubspec.yaml` version and its `CHANGELOG.md` agree, before anything is
/// published.
///
/// Usage: `dart tool/check_release.dart <tag> [--notes <path>]`
///
/// Tag format is `<package_name>-v<version>`. The package directory is found
/// by matching the pubspec `name:` under `packages/`, so directory naming is
/// never hardcoded. Uses only `dart:io` so it needs no dependency resolution.
///
/// Outputs (to the file named by `GITHUB_OUTPUT`, when set): `directory`,
/// `name`, `version`, `prerelease`. With `--notes`, writes the CHANGELOG
/// section for the version to the given path.
///
/// Limitations: regex-based, not a YAML parser; expects `name:` and `version:`
/// at the start of a line, as pub requires.
library;

import 'dart:io';

final _tagPattern = RegExp(
  r'^([a-z][a-z0-9_]*)-v'
  r'((?:0|[1-9]\d*)\.'
  r'(?:0|[1-9]\d*)\.'
  r'(?:0|[1-9]\d*)'
  r'(?:-(?:0|[1-9]\d*|[0-9A-Za-z-]*[A-Za-z-][0-9A-Za-z-]*)'
  r'(?:\.(?:0|[1-9]\d*|[0-9A-Za-z-]*[A-Za-z-][0-9A-Za-z-]*))*)?'
  r'(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?)$',
);

Never _fail(String message) {
  stderr.writeln('release check failed: $message');
  exit(1);
}

void main(List<String> args) {
  if (args.isEmpty) {
    _fail('usage: dart tool/check_release.dart <tag> [--notes <path>]');
  }
  final tag = args.first;
  String? notesPath;
  final notesIndex = args.indexOf('--notes');
  if (notesIndex != -1) {
    if (notesIndex + 1 >= args.length) _fail('--notes needs a path');
    notesPath = args[notesIndex + 1];
  }

  final match = _tagPattern.firstMatch(tag);
  if (match == null) {
    _fail('tag "$tag" does not match <package_name>-v<version>');
  }
  final name = match.group(1)!;
  final version = match.group(2)!;

  final packagesDir = Directory('packages');
  if (!packagesDir.existsSync()) _fail('no packages/ directory found');
  final candidates =
      packagesDir.listSync().whereType<Directory>().where((d) => File('${d.path}/pubspec.yaml').existsSync()).toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  final nameLine = RegExp(r'^name:[ \t]*([a-z][a-z0-9_]*)[ \t]*$', multiLine: true);

  final versionLine = RegExp(r'^version:[ \t]*(\S+)[ \t]*$', multiLine: true);

  final matching = <Directory>[];
  for (final dir in candidates) {
    final text = File('${dir.path}/pubspec.yaml').readAsStringSync();
    if (nameLine.firstMatch(text)?.group(1) == name) matching.add(dir);
  }
  if (matching.isEmpty) _fail('no package named "$name" under packages/');
  if (matching.length > 1) _fail('several packages are named "$name"');
  final dir = matching.single;
  final directory = dir.path.replaceAll('\\', '/');

  final pubspec = File('${dir.path}/pubspec.yaml').readAsStringSync();
  final pubspecVersion = versionLine.firstMatch(pubspec)?.group(1);
  if (pubspecVersion != version) {
    _fail('tag version $version != pubspec version $pubspecVersion');
  }

  final changelogFile = File('${dir.path}/CHANGELOG.md');
  if (!changelogFile.existsSync()) _fail('missing $directory/CHANGELOG.md');
  final lines = changelogFile.readAsLinesSync();
  final heading = RegExp('^##\\s+\\[?v?${RegExp.escape(version)}\\]?(?:\\s|\$)');
  final start = lines.indexWhere(heading.hasMatch);
  if (start == -1) _fail('CHANGELOG.md has no "## $version" entry');
  var end = lines.length;
  for (var i = start + 1; i < lines.length; i++) {
    if (lines[i].startsWith('## ')) {
      end = i;
      break;
    }
  }
  final notes = lines.sublist(start + 1, end).join('\n').trim();
  if (notes.isEmpty) _fail('CHANGELOG.md entry for $version is empty');

  if (notesPath != null) File(notesPath).writeAsStringSync('$notes\n');

  final versionWithoutBuildMetadata = version.split('+').first;
  final prerelease = versionWithoutBuildMetadata.contains('-');
  final outputPath = Platform.environment['GITHUB_OUTPUT'];
  if (outputPath != null && outputPath.isNotEmpty) {
    File(outputPath).writeAsStringSync(
      'directory=$directory\n'
      'name=$name\n'
      'version=$version\n'
      'prerelease=$prerelease\n',
      mode: FileMode.append,
    );
  }
  stdout.writeln('ok: $name $version ($directory), prerelease=$prerelease');
}
