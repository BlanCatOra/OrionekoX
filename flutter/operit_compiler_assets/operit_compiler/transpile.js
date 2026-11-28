// The compiler context parses source as data. The tool runner executes the derived modules.
(function transpile(request) {
  'use strict';
  const {fileName, source, inspectOnly = false} = request;
  if (typeof fileName !== 'string' || typeof source !== 'string' ||
      /[\\:\u0000-\u001f\u007f]/.test(fileName) ||
      fileName.split('/').some(part => !part || part === '.' || part === '..')) {
    throw new TypeError('Invalid compilation input');
  }
  const lowerName = fileName.toLowerCase();
  if (
      !(inspectOnly ? lowerName.endsWith('.js') : lowerName.endsWith('.ts') &&
        !lowerName.endsWith('.d.ts'))) {
    throw new TypeError('Invalid compilation input');
  }

  const result = {version: ts.version, fileName, output: null, diagnostics: [], imports: []};
  const target = ts.ScriptTarget.ES2020;
  let output = source;
  if (!inspectOnly) {
    const compiled = ts.transpileModule(source, {
      fileName,
      reportDiagnostics: true,
      compilerOptions: {
        target,
        module: ts.ModuleKind.CommonJS,
        isolatedModules: true,
        esModuleInterop: true,
        experimentalDecorators: true,
        newLine: ts.NewLineKind.LineFeed,
      },
    });
    for (const diagnostic of compiled.diagnostics) {
      if (diagnostic.category !== ts.DiagnosticCategory.Error) continue;
      const position = diagnostic.file && diagnostic.start !== undefined
        ? location(diagnostic.file, diagnostic.start)
        : {};
      result.diagnostics.push({
        file: fileName,
        code: diagnostic.code,
        message: ts.flattenDiagnosticMessageText(diagnostic.messageText, '\n'),
        ...position,
      });
    }
    if (result.diagnostics.length) return JSON.stringify(result);
    output = compiled.outputText;
  }

  const js = ts.createSourceFile(fileName, output, target, false, ts.ScriptKind.JS);
  const calls = [];
  visit(js, node => {
    const literal = requireArgument(node);
    if (literal) calls.push(literal);
  });
  const positions = inspectOnly || calls.length === 0 ? null : sourceImportPositions();
  const edits = [];
  for (const literal of calls) {
    const original = literal.text;
    const start = literal.getStart(js);
    const where = inspectOnly ? location(js, start) : positions.get(original)?.shift();
    const specifier = runtimePath(original);
    result.imports.push({specifier, ...where, ...(specifier === original
      ? {} : {originalSpecifier: original})});
    if (original !== specifier) {
      edits.push({start, end: literal.end, text: JSON.stringify(specifier)});
    }
  }
  for (const edit of edits.reverse()) {
    output = output.slice(0, edit.start) + edit.text + output.slice(edit.end);
  }

  try {
    // Parse with the same CommonJS parameters as the runtime, without invoking the body.
    Function('module', 'exports', 'require', '__filename', '__dirname', output);
  } catch (error) {
    result.diagnostics.push({file: fileName, code: 'COMMONJS', message: error.message});
    return JSON.stringify(result);
  }
  result.output = output;
  return JSON.stringify(result);

  function runtimePath(specifier) {
    return (specifier.startsWith('./') || specifier.startsWith('../')) &&
      specifier.endsWith('.ts') && !specifier.endsWith('.d.ts')
      ? specifier.slice(0, -3) + '.js'
      : specifier;
  }

  function location(document, offset) {
    const {line, character} = document.getLineAndCharacterOfPosition(offset);
    return {line: line + 1, column: character + 1};
  }

  function visit(node, read) {
    read(node);
    ts.forEachChild(node, child => visit(child, read));
  }

  function requireArgument(node) {
    if (!ts.isCallExpression(node) || !ts.isIdentifier(node.expression) ||
        node.expression.text !== 'require' || node.arguments.length !== 1) return null;
    const argument = node.arguments[0];
    return ts.isStringLiteralLike(argument) ? argument : null;
  }

  function sourceImportPositions() {
    const document = ts.createSourceFile(fileName, source, target, false, ts.ScriptKind.TS);
    const bySpecifier = new Map();
    visit(document, node => {
      let literal = requireArgument(node);
      if ((ts.isImportDeclaration(node) && !node.importClause?.isTypeOnly) ||
          (ts.isExportDeclaration(node) && !node.isTypeOnly)) {
        literal = node.moduleSpecifier;
      } else if (ts.isImportEqualsDeclaration(node) && !node.isTypeOnly &&
                 ts.isExternalModuleReference(node.moduleReference)) {
        literal = node.moduleReference.expression;
      } else if (ts.isCallExpression(node) && node.expression.kind === ts.SyntaxKind.ImportKeyword) {
        literal = node.arguments[0];
      }
      if (!literal || !ts.isStringLiteralLike(literal)) return;
      let matches = bySpecifier.get(literal.text);
      if (!matches) bySpecifier.set(literal.text, matches = []);
      matches.push(location(document, literal.getStart(document)));
    });
    return bySpecifier;
  }
})
