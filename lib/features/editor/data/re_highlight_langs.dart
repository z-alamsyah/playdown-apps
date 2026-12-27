// The highlighter languages the editor knows (keys used by languageOf in
// file_kind.dart). Only these grammars are compiled into the app.
//
// Owner: W4-C (editor).

import 'package:re_highlight/languages/bash.dart';
import 'package:re_highlight/languages/cpp.dart';
import 'package:re_highlight/languages/csharp.dart';
import 'package:re_highlight/languages/css.dart';
import 'package:re_highlight/languages/dart.dart';
import 'package:re_highlight/languages/dockerfile.dart';
import 'package:re_highlight/languages/go.dart';
import 'package:re_highlight/languages/graphql.dart';
import 'package:re_highlight/languages/ini.dart';
import 'package:re_highlight/languages/java.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/languages/kotlin.dart';
import 'package:re_highlight/languages/less.dart';
import 'package:re_highlight/languages/lua.dart';
import 'package:re_highlight/languages/makefile.dart';
import 'package:re_highlight/languages/markdown.dart';
import 'package:re_highlight/languages/php.dart';
import 'package:re_highlight/languages/protobuf.dart';
import 'package:re_highlight/languages/python.dart';
import 'package:re_highlight/languages/ruby.dart';
import 'package:re_highlight/languages/rust.dart';
import 'package:re_highlight/languages/scss.dart';
import 'package:re_highlight/languages/sql.dart';
import 'package:re_highlight/languages/swift.dart';
import 'package:re_highlight/languages/typescript.dart';
import 'package:re_highlight/languages/xml.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/re_highlight.dart';

final Map<String, Mode> editorLanguages = {
  'typescript': langTypescript,
  'javascript': langJavascript,
  'json': langJson,
  'markdown': langMarkdown,
  'dart': langDart,
  'go': langGo,
  'rust': langRust,
  'python': langPython,
  'ruby': langRuby,
  'java': langJava,
  'kotlin': langKotlin,
  'swift': langSwift,
  'cpp': langCpp,
  'csharp': langCsharp,
  'php': langPhp,
  'bash': langBash,
  'yaml': langYaml,
  'ini': langIni,
  'xml': langXml,
  'css': langCss,
  'scss': langScss,
  'less': langLess,
  'sql': langSql,
  'lua': langLua,
  'protobuf': langProtobuf,
  'graphql': langGraphql,
  'dockerfile': langDockerfile,
  'makefile': langMakefile,
};
