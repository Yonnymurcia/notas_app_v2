import 'dart:convert';
import 'dart:io'; // Para usar exit(0) y cerrar la app
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // Para usar SystemNavigator.pop()
import 'package:http/http.dart' as http;
import 'package:connectivity_plus/connectivity_plus.dart';

import '../services/database_helper.dart';

// Modelo de datos que representa una nota
class Nota {
  final String id;
  final String titulo;
  final String contenido;

  Nota({required this.id, required this.titulo, required this.contenido});

  // Convierte un JSON recibido desde la API en un objeto Nota
  factory Nota.fromJson(Map<String, dynamic> json) {
    return Nota(
      id: json['id'].toString(),
      titulo: json['titulo'] ?? '',
      contenido: json['contenido'] ?? '',
    );
  }

  // Convierte un registro de la BD local (Map) en un objeto Nota
  factory Nota.fromMap(Map<String, dynamic> map) {
    return Nota(
      id: map['id'].toString(),
      titulo: map['titulo'] ?? '',
      contenido: map['contenido'] ?? '',
    );
  }

  // Convierte un objeto Nota a un Map para poder guardarlo en la BD local
  Map<String, dynamic> toDbMap() {
    return {
      'id': int.tryParse(id) ?? 0,
      'titulo': titulo,
      'contenido': contenido,
      'usuario_id': 0,
    };
  }
}

// Pantalla principal donde se muestran, crean, editan y eliminan las notas
class NotasPage extends StatefulWidget {
  final String token; // Token de autenticación JWT recibido al iniciar sesión

  const NotasPage({Key? key, required this.token}) : super(key: key);

  @override
  State<NotasPage> createState() => _NotasPageState();
}

class _NotasPageState extends State<NotasPage> {
  late DatabaseHelper dbHelper; // Controlador de la BD local SQLite
  late Future<void> _notasFuture; // Futuro usado para cargar las notas
  List<Nota> _notas = []; // Lista de notas que se mostrarán en pantalla
  bool _hayConexion = true; // Indica si hay conexión a internet o no

  @override
  void initState() {
    super.initState();
    dbHelper = DatabaseHelper.instance; // Inicializa la BD local
    _notasFuture = _inicializarYcargarNotas(); // Carga inicial de notas
  }

  // Inicializa la carga de notas: primero revisa conexión
  Future<void> _inicializarYcargarNotas() async {
    final connectivityResult = await (Connectivity().checkConnectivity());
    if (connectivityResult == ConnectivityResult.none) {
      // No hay conexión → solo carga desde la BD local
      _hayConexion = false;
      await _cargarNotasLocales();
    } else {
      // Hay conexión → primero carga locales y luego sincroniza con API
      _hayConexion = true;
      await _cargarNotasLocales();
      await _cargarNotasAPI();
    }
  }

  // Carga las notas almacenadas en la base de datos local
  Future<void> _cargarNotasLocales() async {
    try {
      final data = await dbHelper.getNotas();
      final locales = data.map((m) => Nota.fromMap(m)).toList();
      if (mounted) {
        setState(() {
          _notas = locales;
        });
      }
    } catch (e) {
      debugPrint('Error cargando notas locales: $e');
      rethrow;
    }
  }

  // Carga las notas desde la API y actualiza también la BD local
  Future<void> _cargarNotasAPI() async {
    try {
      final response = await http.get(
        Uri.parse('http://10.0.2.2:4000/api/notas'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as List;
        final notasCargadas = data.map((item) => Nota.fromJson(item)).toList();

        // Guarda/actualiza las notas en la BD local
        final notasParaDb = notasCargadas.map((n) => n.toDbMap()).toList();
        try {
          await dbHelper.upsertNotas(notasParaDb);
        } catch (e) {
          debugPrint('Error guardando notas en BD local: $e');
        }

        if (mounted) {
          setState(() {
            _notas = notasCargadas;
          });
        }
      } else {
        debugPrint('API devolvió status ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('Error petición API: $e');
    }
  }

  // Crea una nueva nota en el servidor (no funciona en modo offline)
  Future<void> _crearNota(String titulo, String contenido) async {
    if (!_hayConexion) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se puede crear notas en modo offline.')),
      );
      return;
    }

    final response = await http.post(
      Uri.parse('http://10.0.2.2:4000/api/notas'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${widget.token}',
      },
      body: json.encode({'titulo': titulo, 'contenido': contenido}),
    );

    if (response.statusCode == 201) {
      await _cargarNotasAPI(); // Recarga las notas después de crear
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error creando nota: ${response.statusCode}')),
      );
    }
  }

  // Actualiza una nota existente en el servidor (no funciona offline)
  Future<void> _actualizarNota(
      Nota nota, String nuevoTitulo, String nuevoContenido) async {
    if (!_hayConexion) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se puede editar notas en modo offline.')),
      );
      return;
    }

    final response = await http.put(
      Uri.parse('http://10.0.2.2:4000/api/notas/${nota.id}'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${widget.token}',
      },
      body: json.encode({'titulo': nuevoTitulo, 'contenido': nuevoContenido}),
    );

    if (response.statusCode == 200) {
      await _cargarNotasAPI(); // Recarga después de actualizar
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Error actualizando nota: ${response.statusCode}')),
      );
    }
  }

  // Elimina una nota en el servidor (no funciona offline)
  Future<void> _eliminarNota(String id) async {
    if (!_hayConexion) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se puede eliminar notas en modo offline.')),
      );
      return;
    }

    final response = await http.delete(
      Uri.parse('http://10.0.2.2:4000/api/notas/$id'),
      headers: {'Authorization': 'Bearer ${widget.token}'},
    );

    if (response.statusCode == 200) {
      await _cargarNotasAPI(); // Recarga después de eliminar
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Error eliminando nota: ${response.statusCode}')),
      );
    }
  }

  // Muestra un diálogo para crear o editar una nota
  void _mostrarDialogoNota({Nota? nota}) {
    final _tituloController = TextEditingController(text: nota?.titulo ?? '');
    final _contenidoController =
        TextEditingController(text: nota?.contenido ?? '');
    final esNuevo = nota == null;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(esNuevo ? 'Nueva Nota' : 'Editar Nota'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: _tituloController,
                  decoration: const InputDecoration(labelText: 'Título')),
              TextField(
                  controller: _contenidoController,
                  decoration: const InputDecoration(labelText: 'Contenido')),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () {
                final titulo = _tituloController.text;
                final contenido = _contenidoController.text;
                if (esNuevo) {
                  _crearNota(titulo, contenido);
                } else {
                  _actualizarNota(nota!, titulo, contenido);
                }
                Navigator.of(context).pop();
              },
              child: const Text('Guardar'),
            ),
          ],
        );
      },
    );
  }

  // Construye la lista de notas en la UI
  Widget _buildListaNotas() {
    return ListView.builder(
      itemCount: _notas.length,
      itemBuilder: (context, index) {
        final nota = _notas[index];
        return Dismissible(
          key: Key(nota.id),
          direction: DismissDirection.endToStart,
          onDismissed: (direction) => _eliminarNota(nota.id),
          background: Container(
            color: Colors.red,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: const Icon(Icons.delete, color: Colors.white),
          ),
          child: Card(
            color: const Color(0xFFF7EDF9), // Fondo lila claro
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: ListTile(
              title: Text(
                nota.titulo,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: Colors.black87,
                  letterSpacing: 0.2,
                ),
              ),
              subtitle: Text(
                nota.contenido,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF6B6B6B),
                  fontSize: 14,
                ),
              ),
              onTap: () => _mostrarDialogoNota(nota: nota), // Editar nota
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Estructura principal de la pantalla
    return Scaffold(
      backgroundColor: const Color(0xFFF8F8FC), // Fondo general gris muy claro
      appBar: AppBar(
        backgroundColor: const Color(0xFF7C4DFF), // Morado
        elevation: 0,
        title: const Text(
          'Mis Notas',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w400,
            fontSize: 22,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          tooltip: 'Salir',
          // 🔹 Aquí cambiamos el botón para mostrar confirmación y cerrar la app
          onPressed: () {
            showDialog(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text("Salir de la aplicación"),
                content: const Text("¿Estás seguro de que deseas salir?"),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text("Cancelar"),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.of(context).pop(); // Cierra el diálogo
                      SystemNavigator
                          .pop(); // Cierra la app (forma recomendada)
                      // exit(0); // Alternativa para forzar cierre
                    },
                    child: const Text("Salir"),
                  ),
                ],
              ),
            );
          },
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync, color: Colors.white),
            tooltip: 'Sincronizar',
            onPressed: () {
              setState(() {
                _notasFuture = _inicializarYcargarNotas(); // Recarga notas
              });
            },
          ),
        ],
        // Aviso visual cuando se está en modo offline
        bottom: !_hayConexion
            ? PreferredSize(
                preferredSize: const Size.fromHeight(30.0),
                child: Container(
                  color: Colors.blue.shade700,
                  width: double.infinity,
                  padding: const EdgeInsets.all(4),
                  child: const Text('Modo Offline',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white)),
                ),
              )
            : null,
      ),
      body: FutureBuilder<void>(
        future: _notasFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator()); // Cargando
          } else if (snapshot.hasError) {
            return Center(
                child: Text('Error al cargar notas: ${snapshot.error}'));
          } else if (_notas.isEmpty) {
            return const Center(child: Text('No tienes notas todavía.'));
          } else {
            return _buildListaNotas(); // Muestra lista de notas
          }
        },
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 12, right: 4),
        child: FloatingActionButton(
          backgroundColor: const Color(0xFF7C4DFF),
          onPressed: () => _mostrarDialogoNota(), // Crear nueva nota
          child: const Icon(Icons.add, color: Colors.white),
          tooltip: 'Crear Nota',
          elevation: 4,
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
    );
  }
}
