import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('notas.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);
    return await openDatabase(path, version: 1, onCreate: _createDB);
  }

  Future _createDB(Database db, int version) async {
    const textType = 'TEXT NOT NULL';
    const intType = 'INTEGER NOT NULL';
    // Hacemos que el 'id' que viene del servidor sea nuestra clave primaria.
    const idPkType = 'INTEGER PRIMARY KEY';

    await db.execute('''
      CREATE TABLE notas ( 
        id ${idPkType}, 
        titulo ${textType},
        contenido ${textType},
        usuario_id ${intType}
      )
    ''');
  }

  // --- NUEVAS FUNCIONES PARA EL MODO OFFLINE ---

  /// Inserta una lista de notas. Si una nota con el mismo ID ya existe,
  /// la reemplaza. Esto es perfecto para sincronizar con el servidor.
  Future<void> upsertNotas(List<dynamic> notas) async {
    final db = await instance.database;
    // Usamos un 'batch' para ejecutar múltiples operaciones a la vez. Es más eficiente.
    final batch = db.batch();

    for (var nota in notas) {
      // Preparamos la inserción. ConflictAlgorithm.replace se encarga de la magia.
      batch.insert('notas', nota as Map<String, dynamic>,
          conflictAlgorithm: ConflictAlgorithm.replace);
    }

    // Ejecutamos todas las operaciones pendientes.
    await batch.commit(noResult: true);
  }

  /// Obtiene todas las notas guardadas en la base de datos local.
  Future<List<Map<String, dynamic>>> getNotas() async {
    final db = await instance.database;
    final result = await db.query('notas');
    return result.toList();
  }

  Future close() async {
    final db = await instance.database;
    db.close();
  }
}
