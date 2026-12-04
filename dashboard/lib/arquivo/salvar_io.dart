import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<String?> salvarTexto(String nome, String conteudo) async {
  final pasta = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  final arquivo = File('${pasta.path}/$nome');
  await arquivo.writeAsString(conteudo);
  return arquivo.path;
}
