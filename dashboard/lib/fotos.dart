import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'api.dart';

/// Mostra a foto de uma entrada (ou de uma pessoa) guardada no Firestore.
class FotoFirestore extends StatelessWidget {
  final int id;
  final bool pessoa;
  final double? largura, altura;
  final BoxFit fit;
  final Widget? semFoto;
  const FotoFirestore.evento(this.id, {super.key, this.largura, this.altura, this.fit = BoxFit.cover, this.semFoto})
      : pessoa = false;
  const FotoFirestore.pessoa(this.id, {super.key, this.largura, this.altura, this.fit = BoxFit.cover, this.semFoto})
      : pessoa = true;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: pessoa ? Fotos.pessoa(id) : Fotos.evento(id),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes != null) {
          return Image.memory(bytes, width: largura, height: altura, fit: fit, gaplessPlayback: true);
        }
        if (snap.connectionState == ConnectionState.done) {
          return semFoto ?? SizedBox(width: largura, height: altura);
        }
        return Container(width: largura, height: altura, color: Colors.black12);
      },
    );
  }
}
