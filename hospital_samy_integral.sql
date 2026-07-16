-- ============================================================================
-- HOSPITAL SAMY INTEGRAL — Script de migración completo (MySQL/MariaDB)
-- Motor: InnoDB | Charset: utf8mb4
-- Incluye: esquema 3FN, claves foráneas, índices, trigger anti-solapamiento
--          de citas, y datos de prueba.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Instalación desde cero: elimina la base anterior si existe y la recrea
-- ----------------------------------------------------------------------------
DROP DATABASE IF EXISTS hospital_samy_integral;
CREATE DATABASE hospital_samy_integral CHARACTER SET utf8mb4;
USE hospital_samy_integral;

SET FOREIGN_KEY_CHECKS = 0;
SET NAMES utf8mb4;

-- ----------------------------------------------------------------------------
-- Limpieza (permite re-ejecutar el script en un entorno de desarrollo)
-- ----------------------------------------------------------------------------
DROP TABLE IF EXISTS auditoria;
DROP TABLE IF EXISTS facturas;
DROP TABLE IF EXISTS consultas;
DROP TABLE IF EXISTS citas;
DROP TABLE IF EXISTS medicos;
DROP TABLE IF EXISTS pacientes;
DROP TABLE IF EXISTS especialidades;
DROP TABLE IF EXISTS usuarios;
DROP TABLE IF EXISTS roles;

SET FOREIGN_KEY_CHECKS = 1;

-- ============================================================================
-- 1. ROLES
-- ============================================================================
CREATE TABLE roles (
    id              INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    nombre          VARCHAR(50) NOT NULL UNIQUE,   -- administrador | recepcionista | medico
    descripcion     VARCHAR(255) NULL,
    created_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ============================================================================
-- 1.1 MÓDULOS Y PERMISOS (permisos configurables por rol y módulo)
-- ============================================================================
-- Nota de seguridad: el rol "administrador" siempre tiene acceso total,
-- resuelto directamente en código (Permisos::puede), sin pasar por esta
-- tabla. Así, un cambio accidental en esta pantalla nunca puede dejar al
-- sistema sin administrador. Estas tablas solo gobiernan recepcionista,
-- médico y cualquier rol nuevo que se agregue a futuro.
CREATE TABLE modulos (
    id              INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    clave           VARCHAR(50) NOT NULL UNIQUE,
    nombre          VARCHAR(100) NOT NULL,
    orden           SMALLINT UNSIGNED NOT NULL DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE permisos (
    id              INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    rol_id          INT UNSIGNED NOT NULL,
    modulo_id       INT UNSIGNED NOT NULL,
    puede_ver       TINYINT(1) NOT NULL DEFAULT 0,
    puede_crear     TINYINT(1) NOT NULL DEFAULT 0,
    puede_editar    TINYINT(1) NOT NULL DEFAULT 0,
    puede_eliminar  TINYINT(1) NOT NULL DEFAULT 0,
    updated_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    UNIQUE KEY uq_permisos_rol_modulo (rol_id, modulo_id),
    CONSTRAINT fk_permisos_rol FOREIGN KEY (rol_id) REFERENCES roles(id) ON DELETE CASCADE,
    CONSTRAINT fk_permisos_modulo FOREIGN KEY (modulo_id) REFERENCES modulos(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ============================================================================
-- 2. USUARIOS (solo personal interno: admin, recepcionista, médico)
-- ============================================================================
CREATE TABLE usuarios (
    id              INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    nombre_usuario  VARCHAR(60) NOT NULL UNIQUE,
    correo          VARCHAR(120) NOT NULL UNIQUE,
    password_hash   VARCHAR(255) NOT NULL,          -- bcrypt (password_hash() de PHP)
    rol_id          INT UNSIGNED NOT NULL,
    estado          ENUM('activo','inactivo') NOT NULL DEFAULT 'activo',
    avatar_ruta     VARCHAR(255) NULL,               -- ruta a imagen subida; si es NULL se generan iniciales en frontend
    intentos_fallidos INT UNSIGNED NOT NULL DEFAULT 0, -- para protección contra fuerza bruta
    bloqueado_hasta   DATETIME NULL,
    ultimo_acceso   DATETIME NULL,
    created_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    deleted_at      TIMESTAMP NULL,
    CONSTRAINT fk_usuarios_rol FOREIGN KEY (rol_id) REFERENCES roles(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    INDEX idx_usuarios_rol (rol_id),
    INDEX idx_usuarios_estado (estado)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
-- NOTA (avatares): esta tabla es la ÚNICA que debe exponer avatar en la UI.
-- La tabla `pacientes` NO tiene columna de avatar — es una restricción de diseño
-- deliberada para que sea imposible mostrar avatar de un paciente por accidente.

-- ============================================================================
-- 3. ESPECIALIDADES
-- ============================================================================
CREATE TABLE especialidades (
    id              INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    nombre          VARCHAR(100) NOT NULL UNIQUE,
    descripcion     TEXT NULL,
    created_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ============================================================================
-- 4. MEDICOS (vinculado 1:1 a un usuario para poder iniciar sesión)
-- ============================================================================
CREATE TABLE medicos (
    id                  INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    usuario_id          INT UNSIGNED NOT NULL UNIQUE,
    especialidad_id     INT UNSIGNED NOT NULL,
    nombres             VARCHAR(100) NOT NULL,
    apellidos           VARCHAR(100) NOT NULL,
    telefono            VARCHAR(30) NULL,
    correo              VARCHAR(120) NULL,
    consultorio         VARCHAR(50) NULL,
    hora_inicio         TIME NOT NULL DEFAULT '08:00:00',
    hora_fin            TIME NOT NULL DEFAULT '17:00:00',
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP NULL,
    CONSTRAINT fk_medicos_usuario FOREIGN KEY (usuario_id) REFERENCES usuarios(id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_medicos_especialidad FOREIGN KEY (especialidad_id) REFERENCES especialidades(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    INDEX idx_medicos_especialidad (especialidad_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ============================================================================
-- 5. PACIENTES  (sin avatar, sin diagnóstico — diagnóstico vive en `consultas`)
-- ============================================================================
CREATE TABLE pacientes (
    id                  INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    nombres             VARCHAR(100) NOT NULL,
    apellidos           VARCHAR(100) NOT NULL,
    correo              VARCHAR(120) NULL,
    telefono            VARCHAR(30) NULL,
    fecha_nacimiento    DATE NULL,
    genero              ENUM('M','F','Otro') NULL,
    direccion           VARCHAR(255) NULL,
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP NULL,
    INDEX idx_pacientes_nombre (apellidos, nombres),
    FULLTEXT INDEX ftx_pacientes_nombre_completo (nombres, apellidos)  -- búsqueda de pacientes por nombre a escala (ver auditoría de eficiencia)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ============================================================================
-- 6. CITAS
-- ============================================================================
CREATE TABLE citas (
    id                  INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    paciente_id         INT UNSIGNED NOT NULL,
    medico_id           INT UNSIGNED NOT NULL,
    fecha_hora          DATETIME NOT NULL,
    duracion_minutos    SMALLINT UNSIGNED NOT NULL DEFAULT 30,
    motivo              VARCHAR(255) NULL,
    estado              ENUM('programada','confirmada','en_curso','completada','cancelada')
                            NOT NULL DEFAULT 'programada',
    notas               TEXT NULL,
    creado_por          INT UNSIGNED NULL,          -- usuario (recepcionista/admin) que agendó
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_citas_paciente FOREIGN KEY (paciente_id) REFERENCES pacientes(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_citas_medico FOREIGN KEY (medico_id) REFERENCES medicos(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_citas_creado_por FOREIGN KEY (creado_por) REFERENCES usuarios(id)
        ON UPDATE CASCADE ON DELETE SET NULL,
    INDEX idx_citas_medico_fecha (medico_id, fecha_hora),   -- clave para validar solapamiento rápido
    INDEX idx_citas_paciente (paciente_id),
    INDEX idx_citas_estado (estado),
    INDEX idx_citas_estado_medico (estado, medico_id)       -- soporta "carga de trabajo por médico" sin escanear toda la tabla
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ============================================================================
-- 7. CONSULTAS (historial clínico — aquí vive el diagnóstico, desacoplado de paciente)
-- ============================================================================
CREATE TABLE consultas (
    id                  INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    cita_id             INT UNSIGNED NULL,           -- NULL si fue atención directa sin cita previa
    paciente_id         INT UNSIGNED NOT NULL,
    medico_id           INT UNSIGNED NOT NULL,
    fecha_consulta      DATETIME NOT NULL,
    diagnostico         TEXT NOT NULL,
    tratamiento         TEXT NULL,
    receta               TEXT NULL,
    observaciones       TEXT NULL,
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_consultas_cita FOREIGN KEY (cita_id) REFERENCES citas(id)
        ON UPDATE CASCADE ON DELETE SET NULL,
    CONSTRAINT fk_consultas_paciente FOREIGN KEY (paciente_id) REFERENCES pacientes(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_consultas_medico FOREIGN KEY (medico_id) REFERENCES medicos(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    INDEX idx_consultas_paciente (paciente_id),
    INDEX idx_consultas_medico (medico_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- La tabla CITAS se creó antes que CONSULTAS (referencia hacia adelante),
-- así que este vínculo se agrega aquí: identifica qué cita fue agendada
-- como seguimiento de qué consulta, para mostrarlo en el historial clínico.
ALTER TABLE citas
    ADD COLUMN consulta_origen_id INT UNSIGNED NULL AFTER paciente_id,
    ADD CONSTRAINT fk_citas_consulta_origen FOREIGN KEY (consulta_origen_id) REFERENCES consultas(id)
        ON UPDATE CASCADE ON DELETE SET NULL,
    ADD INDEX idx_citas_consulta_origen (consulta_origen_id);

-- ============================================================================
-- 8. FACTURAS
-- ============================================================================
CREATE TABLE facturas (
    id                  INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    consulta_id         INT UNSIGNED NOT NULL,
    paciente_id         INT UNSIGNED NOT NULL,
    monto               DECIMAL(10,2) NOT NULL,
    metodo_pago         ENUM('efectivo','tarjeta','transferencia','seguro') NOT NULL,
    estado              ENUM('pendiente','pagado','anulado') NOT NULL DEFAULT 'pendiente',
    fecha_emision       DATE NOT NULL,
    fecha_pago          DATE NULL,
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_facturas_consulta FOREIGN KEY (consulta_id) REFERENCES consultas(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_facturas_paciente FOREIGN KEY (paciente_id) REFERENCES pacientes(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    INDEX idx_facturas_estado (estado),
    INDEX idx_facturas_fecha_emision (fecha_emision)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ============================================================================
-- 9. AUDITORIA (trazabilidad de creación/edición/eliminación)
-- ============================================================================
CREATE TABLE auditoria (
    id                  BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    usuario_id          INT UNSIGNED NULL,
    tabla_afectada      VARCHAR(60) NOT NULL,
    registro_id         INT UNSIGNED NOT NULL,
    accion              ENUM('crear','editar','eliminar') NOT NULL,
    detalles            JSON NULL,                  -- diff / valores relevantes
    ip_origen           VARCHAR(45) NULL,
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_auditoria_usuario FOREIGN KEY (usuario_id) REFERENCES usuarios(id)
        ON UPDATE CASCADE ON DELETE SET NULL,
    INDEX idx_auditoria_tabla (tabla_afectada, registro_id),
    INDEX idx_auditoria_usuario (usuario_id),
    INDEX idx_auditoria_fecha (created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- ============================================================================
-- TRIGGERS: validación de solapamiento de citas a nivel de base de datos
-- (defensa en profundidad — la validación principal debe hacerse también en
--  PHP dentro de una transacción, pero esto blinda la integridad si algo
--  escribe directo a la BD)
--
-- ADVERTENCIA DE PRODUCCIÓN (DEFINER): si este script se ejecuta como 'root'
-- o cualquier usuario que no exista en el servidor de destino, los triggers
-- quedan con ese DEFINER y pueden fallar al restaurar un backup en otro
-- servidor ("The user specified as a definer does not exist"). Antes de
-- desplegar, ejecuta este script con la cuenta de servicio dedicada
-- (ver deploy/01_create_service_account.sql) para que el DEFINER sea
-- 'hospital_samy_svc'@'localhost', no root.
-- ============================================================================
DELIMITER $$

CREATE TRIGGER trg_citas_no_solapamiento_insert
BEFORE INSERT ON citas
FOR EACH ROW
BEGIN
    DECLARE v_conflictos INT;

    IF NEW.estado <> 'cancelada' THEN
        SELECT COUNT(*) INTO v_conflictos
        FROM citas
        WHERE medico_id = NEW.medico_id
          AND estado <> 'cancelada'
          AND fecha_hora < DATE_ADD(NEW.fecha_hora, INTERVAL NEW.duracion_minutos MINUTE)
          AND DATE_ADD(fecha_hora, INTERVAL duracion_minutos MINUTE) > NEW.fecha_hora;

        IF v_conflictos > 0 THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'El médico ya tiene una cita programada en ese horario.';
        END IF;
    END IF;
END$$

CREATE TRIGGER trg_citas_no_solapamiento_update
BEFORE UPDATE ON citas
FOR EACH ROW
BEGIN
    DECLARE v_conflictos INT;

    IF NEW.estado <> 'cancelada' THEN
        SELECT COUNT(*) INTO v_conflictos
        FROM citas
        WHERE medico_id = NEW.medico_id
          AND id <> NEW.id
          AND estado <> 'cancelada'
          AND fecha_hora < DATE_ADD(NEW.fecha_hora, INTERVAL NEW.duracion_minutos MINUTE)
          AND DATE_ADD(fecha_hora, INTERVAL duracion_minutos MINUTE) > NEW.fecha_hora;

        IF v_conflictos > 0 THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'El médico ya tiene una cita programada en ese horario.';
        END IF;
    END IF;
END$$

DELIMITER ;

-- ============================================================================
-- DATOS DE PRUEBA
-- ============================================================================

-- Roles
INSERT INTO roles (id, nombre, descripcion) VALUES
    (1, 'administrador', 'Acceso total al sistema'),
    (2, 'recepcionista', 'Gestión de pacientes, citas y facturación'),
    (3, 'medico', 'Gestión de su agenda, consultas e historial clínico');

-- Módulos (el orden define cómo se listan en la pantalla de permisos)
INSERT INTO modulos (id, clave, nombre, orden) VALUES
    (1, 'pacientes',        'Pacientes',         10),
    (2, 'citas',            'Citas',             20),
    (3, 'historial_clinico','Historial clínico', 30),
    (4, 'facturacion',      'Facturación',       40),
    (5, 'usuarios',         'Usuarios',          50),
    (6, 'medicos',          'Médicos',           60),
    (7, 'especialidades',   'Especialidades',    70);

-- Permisos iniciales: reproducen exactamente el comportamiento que el
-- sistema tenía antes de este módulo (nada cambia hasta que un
-- administrador ajuste algo desde Configuración > Permisos). El rol
-- administrador no necesita filas aquí: siempre tiene acceso total.
INSERT INTO permisos (rol_id, modulo_id, puede_ver, puede_crear, puede_editar, puede_eliminar) VALUES
    -- recepcionista (id 2)
    (2, 1, 1, 1, 1, 1), -- pacientes
    (2, 2, 1, 1, 1, 0), -- citas
    (2, 3, 1, 0, 0, 0), -- historial_clinico (solo consulta; no diagnostica)
    (2, 4, 1, 1, 1, 0), -- facturacion
    (2, 5, 0, 0, 0, 0), -- usuarios
    (2, 6, 0, 0, 0, 0), -- medicos
    (2, 7, 0, 0, 0, 0), -- especialidades
    -- medico (id 3)
    (3, 1, 0, 0, 0, 0), -- pacientes
    (3, 2, 1, 1, 1, 0), -- citas (su propia agenda)
    (3, 3, 1, 1, 1, 0), -- historial_clinico
    (3, 4, 0, 0, 0, 0), -- facturacion
    (3, 5, 0, 0, 0, 0), -- usuarios
    (3, 6, 0, 0, 0, 0), -- medicos
    (3, 7, 0, 0, 0, 0); -- especialidades

-- Usuarios (2 administrativos + 5 vinculados a médicos = 7 en total)
-- password para todos en este seed: "Password123" (bcrypt de ejemplo)
INSERT INTO usuarios (id, nombre_usuario, correo, password_hash, rol_id, estado, ultimo_acceso) VALUES
    (1, 'admin.samy',      'admin@hospitalsamy.test',        '$2y$10$abcdefghijklmnopqrstuuXW1wq0f8H0m1QO0m1QO0m1QO0m1QOe', 1, 'activo', '2026-07-10 08:15:00'),
    (2, 'recepcion.maria', 'maria.recepcion@hospitalsamy.test','$2y$10$abcdefghijklmnopqrstuuXW1wq0f8H0m1QO0m1QO0m1QO0m1QOe', 2, 'activo', '2026-07-11 07:50:00'),
    (3, 'dr.torres',       'j.torres@hospitalsamy.test',     '$2y$10$abcdefghijklmnopqrstuuXW1wq0f8H0m1QO0m1QO0m1QO0m1QOe', 3, 'activo', '2026-07-11 08:02:00'),
    (4, 'dra.mendez',      'l.mendez@hospitalsamy.test',     '$2y$10$abcdefghijklmnopqrstuuXW1wq0f8H0m1QO0m1QO0m1QO0m1QOe', 3, 'activo', '2026-07-11 08:05:00'),
    (5, 'dr.rojas',        'p.rojas@hospitalsamy.test',      '$2y$10$abcdefghijklmnopqrstuuXW1wq0f8H0m1QO0m1QO0m1QO0m1QOe', 3, 'activo', '2026-07-10 16:40:00'),
    (6, 'dra.paredes',     'c.paredes@hospitalsamy.test',    '$2y$10$abcdefghijklmnopqrstuuXW1wq0f8H0m1QO0m1QO0m1QO0m1QOe', 3, 'activo', '2026-07-11 09:10:00'),
    (7, 'dr.vargas',       'e.vargas@hospitalsamy.test',     '$2y$10$abcdefghijklmnopqrstuuXW1wq0f8H0m1QO0m1QO0m1QO0m1QOe', 3, 'inactivo', NULL);

-- Especialidades (mínimo 3)
INSERT INTO especialidades (id, nombre, descripcion) VALUES
    (1, 'Medicina General', 'Atención primaria y consulta general'),
    (2, 'Pediatría', 'Atención médica infantil'),
    (3, 'Cardiología', 'Diagnóstico y tratamiento de enfermedades del corazón'),
    (4, 'Dermatología', 'Diagnóstico y tratamiento de enfermedades de la piel');

-- Médicos (mínimo 5, vinculados 1:1 a usuarios con rol médico)
INSERT INTO medicos (id, usuario_id, especialidad_id, nombres, apellidos, telefono, correo, consultorio, hora_inicio, hora_fin) VALUES
    (1, 3, 1, 'Julián',   'Torres',   '555-0101', 'j.torres@hospitalsamy.test',  'Consultorio 1', '08:00:00', '16:00:00'),
    (2, 4, 2, 'Lucía',    'Méndez',   '555-0102', 'l.mendez@hospitalsamy.test',  'Consultorio 2', '09:00:00', '17:00:00'),
    (3, 5, 3, 'Pedro',    'Rojas',    '555-0103', 'p.rojas@hospitalsamy.test',   'Consultorio 3', '07:30:00', '15:30:00'),
    (4, 6, 4, 'Carla',    'Paredes',  '555-0104', 'c.paredes@hospitalsamy.test', 'Consultorio 4', '10:00:00', '18:00:00'),
    (5, 7, 1, 'Esteban',  'Vargas',   '555-0105', 'e.vargas@hospitalsamy.test',  'Consultorio 5', '08:00:00', '14:00:00');

-- Pacientes (mínimo 20)
INSERT INTO pacientes (id, nombres, apellidos, correo, telefono, fecha_nacimiento, genero, direccion) VALUES
    (1,  'Ana',      'García',    'ana.garcia@mail.test',      '555-1001', '1990-03-14', 'F', 'Calle 10 #5-20'),
    (2,  'Luis',     'Hernández', 'luis.hernandez@mail.test',  '555-1002', '1985-07-22', 'M', 'Carrera 8 #12-34'),
    (3,  'Marta',    'López',     'marta.lopez@mail.test',     '555-1003', '2001-11-02', 'F', 'Av. Central 45'),
    (4,  'Carlos',   'Ramírez',   'carlos.ramirez@mail.test',  '555-1004', '1978-01-30', 'M', 'Calle 22 #8-19'),
    (5,  'Sofía',    'Castro',    'sofia.castro@mail.test',    '555-1005', '1995-05-18', 'F', 'Diagonal 5 #3-11'),
    (6,  'Jorge',    'Morales',   'jorge.morales@mail.test',   '555-1006', '1962-09-09', 'M', 'Calle 30 #7-45'),
    (7,  'Valeria',  'Ortiz',     'valeria.ortiz@mail.test',   '555-1007', '2010-02-25', 'F', 'Carrera 15 #22-10'),
    (8,  'Andrés',   'Silva',     'andres.silva@mail.test',    '555-1008', '1999-12-05', 'M', 'Av. Norte 88'),
    (9,  'Camila',   'Vega',      'camila.vega@mail.test',     '555-1009', '1988-06-11', 'F', 'Calle 40 #9-30'),
    (10, 'Diego',    'Cárdenas',  'diego.cardenas@mail.test',  '555-1010', '1975-04-03', 'M', 'Carrera 3 #14-27'),
    (11, 'Isabella', 'Reyes',     'isabella.reyes@mail.test',  '555-1011', '2015-08-19', 'F', 'Calle 18 #6-14'),
    (12, 'Mateo',    'Suárez',    'mateo.suarez@mail.test',    '555-1012', '1992-10-27', 'M', 'Av. Sur 120'),
    (13, 'Daniela',  'Pineda',    'daniela.pineda@mail.test',  '555-1013', '1983-02-08', 'F', 'Carrera 20 #11-05'),
    (14, 'Felipe',   'Gutiérrez', 'felipe.gutierrez@mail.test','555-1014', '1970-07-16', 'M', 'Calle 55 #4-22'),
    (15, 'Paula',    'Cruz',      'paula.cruz@mail.test',      '555-1015', '2003-03-29', 'F', 'Diagonal 12 #8-40'),
    (16, 'Ricardo',  'Fuentes',   'ricardo.fuentes@mail.test', '555-1016', '1980-11-21', 'M', 'Carrera 9 #17-33'),
    (17, 'Natalia',  'Rincón',    'natalia.rincon@mail.test',  '555-1017', '1997-01-13', 'F', 'Calle 27 #10-18'),
    (18, 'Sebastián','Molina',    'sebastian.molina@mail.test','555-1018', '2008-09-06', 'M', 'Av. Central 200'),
    (19, 'Gabriela', 'Torres',    'gabriela.torres@mail.test', '555-1019', '1965-05-30', 'F', 'Carrera 6 #21-09'),
    (20, 'Tomás',    'Jiménez',   'tomas.jimenez@mail.test',   '555-1020', '1991-08-24', 'M', 'Calle 33 #15-12');

-- Citas (mínimo 30, en distintos estados, repartidas entre los 5 médicos)
INSERT INTO citas (id, paciente_id, medico_id, fecha_hora, duracion_minutos, motivo, estado, notas, creado_por) VALUES
    (1,  1,  1, '2026-07-13 08:00:00', 30, 'Control general',        'completada',  NULL, 2),
    (2,  2,  1, '2026-07-13 08:30:00', 30, 'Dolor abdominal',        'completada',  NULL, 2),
    (3,  3,  2, '2026-07-13 09:00:00', 30, 'Control pediátrico',     'completada',  NULL, 2),
    (4,  4,  3, '2026-07-13 07:30:00', 30, 'Chequeo cardiológico',   'completada',  NULL, 2),
    (5,  5,  4, '2026-07-13 10:00:00', 30, 'Erupción cutánea',       'completada',  NULL, 2),
    (6,  6,  1, '2026-07-13 09:00:00', 30, 'Gripe',                  'confirmada',  NULL, 2),
    (7,  7,  2, '2026-07-13 09:30:00', 30, 'Vacunación',             'confirmada',  NULL, 2),
    (8,  8,  5, '2026-07-13 08:00:00', 30, 'Consulta general',       'confirmada',  NULL, 2),
    (9,  9,  3, '2026-07-13 08:00:00', 30, 'Palpitaciones',          'programada',  NULL, 2),
    (10, 10, 4, '2026-07-13 10:30:00', 30, 'Revisión de lunar',      'programada',  NULL, 2),
    (11, 11, 2, '2026-07-14 09:00:00', 30, 'Control de crecimiento', 'programada',  NULL, 2),
    (12, 12, 1, '2026-07-14 08:00:00', 30, 'Dolor de espalda',       'programada',  NULL, 2),
    (13, 13, 3, '2026-07-14 07:30:00', 30, 'Hipertensión',           'programada',  NULL, 2),
    (14, 14, 5, '2026-07-14 08:30:00', 30, 'Consulta general',       'programada',  NULL, 2),
    (15, 15, 4, '2026-07-14 11:00:00', 30, 'Acné',                   'programada',  NULL, 2),
    (16, 16, 1, '2026-07-14 09:30:00', 30, 'Fiebre',                 'cancelada',   'Paciente no pudo asistir', 2),
    (17, 17, 2, '2026-07-14 10:00:00', 30, 'Control pediátrico',     'cancelada',   'Reprogramar', 2),
    (18, 18, 3, '2026-07-14 08:30:00', 30, 'Dolor de pecho',         'en_curso',    NULL, 2),
    (19, 19, 4, '2026-07-14 12:00:00', 30, 'Dermatitis',             'en_curso',    NULL, 2),
    (20, 20, 5, '2026-07-14 09:00:00', 30, 'Consulta general',       'programada',  NULL, 2),
    (21, 1,  2, '2026-07-15 09:00:00', 30, 'Seguimiento',            'programada',  NULL, 2),
    (22, 2,  3, '2026-07-15 07:30:00', 30, 'Control cardiológico',   'programada',  NULL, 2),
    (23, 3,  1, '2026-07-15 08:00:00', 30, 'Malestar general',       'programada',  NULL, 2),
    (24, 4,  4, '2026-07-15 10:00:00', 30, 'Revisión dermatológica', 'programada',  NULL, 2),
    (25, 5,  5, '2026-07-15 08:30:00', 30, 'Consulta general',       'programada',  NULL, 2),
    (26, 6,  2, '2026-07-15 09:30:00', 30, 'Vacunación',             'confirmada',  NULL, 2),
    (27, 7,  1, '2026-07-16 08:00:00', 30, 'Chequeo anual',          'programada',  NULL, 2),
    (28, 8,  3, '2026-07-16 07:30:00', 30, 'Arritmia',               'programada',  NULL, 2),
    (29, 9,  4, '2026-07-16 10:00:00', 30, 'Consulta dermatológica', 'programada',  NULL, 2),
    (30, 10, 5, '2026-07-16 08:30:00', 30, 'Consulta general',       'programada',  NULL, 2);

-- Consultas (mínimo 10 — vinculadas a las citas 'completada')
INSERT INTO consultas (id, cita_id, paciente_id, medico_id, fecha_consulta, diagnostico, tratamiento, receta, observaciones) VALUES
    (1,  1, 1,  1, '2026-07-13 08:25:00', 'Cuadro viral leve',            'Reposo e hidratación',              'Paracetamol 500mg c/8h por 3 días', 'Sin signos de alarma'),
    (2,  2, 2,  1, '2026-07-13 08:55:00', 'Gastritis leve',               'Dieta blanda',                       'Omeprazol 20mg c/24h por 7 días',   'Control en 2 semanas si persiste'),
    (3,  3, 3,  2, '2026-07-13 09:25:00', 'Desarrollo pediátrico normal', 'Ninguno',                             NULL,                                 'Vacunas al día'),
    (4,  4, 4,  3, '2026-07-13 07:55:00', 'Hipertensión arterial estadio 1', 'Cambios en estilo de vida',       'Losartán 50mg c/24h',                'Control en 1 mes'),
    (5,  5, 5,  4, '2026-07-13 10:25:00', 'Dermatitis de contacto',       'Evitar alérgeno identificado',       'Crema con hidrocortisona 1% c/12h', 'Mejoría esperada en 5 días'),
    (6,  NULL, 6, 1, '2026-07-10 15:00:00', 'Faringitis aguda',           'Reposo vocal e hidratación',         'Amoxicilina 500mg c/8h por 7 días', 'Atención directa sin cita previa'),
    (7,  NULL, 9, 3, '2026-07-09 11:00:00', 'Arritmia sinusal benigna',   'Observación',                         NULL,                                 'Solicitar electrocardiograma de control'),
    (8,  NULL, 12,1, '2026-07-08 09:00:00', 'Lumbalgia mecánica',         'Fisioterapia',                       'Ibuprofeno 400mg c/8h por 5 días',  'Evitar cargar peso'),
    (9,  NULL, 15,4, '2026-07-07 14:00:00', 'Acné vulgar moderado',       'Rutina de limpieza facial',          'Peróxido de benzoilo 5% tópico',    'Control en 4 semanas'),
    (10, NULL, 18,3, '2026-07-06 10:00:00', 'Dolor torácico atípico',     'Estudios complementarios',            NULL,                                 'Derivado a cardiología especializada');

-- Facturas (una por cada consulta)
INSERT INTO facturas (id, consulta_id, paciente_id, monto, metodo_pago, estado, fecha_emision, fecha_pago) VALUES
    (1,  1,  1,  45.00,  'efectivo',      'pagado',    '2026-07-13', '2026-07-13'),
    (2,  2,  2,  60.00,  'tarjeta',       'pagado',    '2026-07-13', '2026-07-13'),
    (3,  3,  3,  50.00,  'seguro',        'pendiente', '2026-07-13', NULL),
    (4,  4,  4,  70.00,  'transferencia', 'pagado',    '2026-07-13', '2026-07-13'),
    (5,  5,  5,  55.00,  'efectivo',      'pagado',    '2026-07-13', '2026-07-13'),
    (6,  6,  6,  40.00,  'efectivo',      'pagado',    '2026-07-10', '2026-07-10'),
    (7,  7,  9,  65.00,  'seguro',        'pendiente', '2026-07-09', NULL),
    (8,  8,  12, 48.00,  'tarjeta',       'pagado',    '2026-07-08', '2026-07-08'),
    (9,  9,  15, 52.00,  'efectivo',      'anulado',   '2026-07-07', NULL),
    (10, 10, 18, 80.00,  'transferencia', 'pendiente', '2026-07-06', NULL);

-- Auditoría (ejemplo de registros — en producción esto lo llenan los triggers/hooks de la app)
INSERT INTO auditoria (usuario_id, tabla_afectada, registro_id, accion, detalles, ip_origen) VALUES
    (2, 'citas',      1, 'crear',  JSON_OBJECT('paciente_id', 1, 'medico_id', 1, 'fecha_hora', '2026-07-13 08:00:00'), '127.0.0.1'),
    (1, 'usuarios',   7, 'editar', JSON_OBJECT('campo', 'estado', 'de', 'activo', 'a', 'inactivo'), '127.0.0.1'),
    (2, 'facturas',   9, 'editar', JSON_OBJECT('campo', 'estado', 'de', 'pendiente', 'a', 'anulado'), '127.0.0.1');

-- ============================================================================
-- FIN DEL SCRIPT
-- ============================================================================
