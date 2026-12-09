import { renderizadorCeldaTruncada } from "../core/celda-truncada.js";

var rutaMid = "/Habitacion/Mid/MidHabitaciones.cs";

function siNo(valor) {
    return valor ? "Sí" : "No";
}

/*
 * Documentar las funciones más complejas
    
*/
function tipoSexoBanoParaFormulario(codigo) {
    if (!codigo) return "MIXTO";
    var u = String(codigo).trim().toUpperCase();
    if (u === "M" || u === "HOMBRE") return "HOMBRE";
    if (u === "F" || u === "MUJER") return "MUJER";
    if (u === "MIXTO") return "MIXTO";
    return "MIXTO";
}

function opcionesTipoSexoBano() {
    return [
        { value: "MIXTO", text: "Mixto" },
        { value: "HOMBRE", text: "Hombre" },
        { value: "MUJER", text: "Mujer" }
    ];
}


export function crearHabitacion(dependencias) {
    function mid(opcion, datos, enviarMid) {
        var enviar = enviarMid || dependencias.enviar;
        return enviar(rutaMid, Object.assign({ opcion: opcion }, datos || {}));
    }

    function obtenerCatalogo() {
        return dependencias.obtenerCatalogoHabitacion ? dependencias.obtenerCatalogoHabitacion() : null;
    }

    var recargaSinBloqueo = { bloquearPantalla: false };
    var sincronizacionListado = null;

    function enlazarSincronizacionListado(deps) {
        sincronizacionListado = deps;
    }

    function recargarModuloVisible() {
        var activo = document.querySelector(".modulo:not([hidden])");
        return activo ? dependencias.cargar(activo.dataset.id, recargaSinBloqueo) : null;
    }

    function filasDeRespuesta(respuesta) {
        if (!respuesta) return [];
        if (Array.isArray(respuesta)) return respuesta;
        if (Array.isArray(respuesta.filas)) return respuesta.filas;
        return [];
    }

    function modoDeIdModulo(idModulo) {
        if (idModulo === "banos") return "banos";
        if (idModulo === "tiposcama") return "tiposcama";
        return "habitaciones";
    }

    function contextoListadoVisible() {
        var activo = document.querySelector(".modulo:not([hidden])");
        if (!activo) return null;
        var idModulo = activo.dataset.id;
        return { nodo: activo, idModulo: idModulo, modo: modoDeIdModulo(idModulo) };
    }

    function opcionesSexo(catalogo) {
        return (catalogo.sexos || []).map(function (s) {
            return { value: s.codigo, text: s.etiqueta };
        });
    }

    function opcionesEstado(catalogo) {
        return (catalogo.estadosHabitacion || []).map(function (s) {
            return { value: s.codigo, text: s.etiqueta };
        });
    }

    function modulosDePabellon(catalogo, pabellonId) {
        return dependencias.aOpcion((catalogo.modulos || []).filter(function (m) {
            return !pabellonId || String(m.padreId) === String(pabellonId);
        }));
    }

    function filtrosHabitaciones() {
        var catalogo = obtenerCatalogo() || { pabellones: [], modulos: [], estadosHabitacion: [] };
        return [
            dependencias.campo("pabellonId", "Pabellón", "select", dependencias.aOpcion(catalogo.pabellones)),
            dependencias.campo("moduloId", "Módulo", "select", dependencias.aOpcion(catalogo.modulos)),
            dependencias.campo("estado", "Estado", "select", opcionesEstado(catalogo)),
            dependencias.campo("soloActivas", "Solo activas", "select", [
                { value: "1", text: "Sí" },
                { value: "0", text: "No (todas)" }
            ], { valor: "0" })
        ];
    }

    function filtrosBanos() {
        return [
            dependencias.campo("soloActivos", "Solo activos", "select", [
                { value: "1", text: "Sí" },
                { value: "0", text: "No (todos)" }
            ], { valor: "0" })
        ];
    }

    function filtrosTiposCama() {
        return [
            dependencias.campo("soloActivos", "Solo activos", "select", [
                { value: "1", text: "Sí" },
                { value: "0", text: "No (todos)" }
            ], { valor: "0" })
        ];
    }

    function filtros(modo) {
        if (modo === "banos") return filtrosBanos();
        if (modo === "tiposcama") return filtrosTiposCama();
        return filtrosHabitaciones();
    }

    function filtroInicial(modo) {
        if (modo === "banos" || modo === "tiposcama") return { soloActivos: 0 };
        return { soloActivas: 0 };
    }

    function buscarHabitaciones(filtro, enviarMid) {
        return mid("listar", {
            pabellonId: dependencias.numero(filtro.pabellonId) || null,
            moduloId: dependencias.numero(filtro.moduloId) || null,
            estado: filtro.estado || null,
            soloActivas: dependencias.numero(filtro.soloActivas) ?? 0
        }, enviarMid);
    }

    function buscarBanos(filtro, enviarMid) {
        return mid("listarbanos", {
            soloActivos: dependencias.numero(filtro.soloActivos) ?? 0
        }, enviarMid);
    }

    function buscarTiposCama(filtro, enviarMid) {
        return mid("listartiposcama", {
            soloActivos: dependencias.numero(filtro.soloActivos) ?? 0
        }, enviarMid);
    }

    function buscar(filtro, modo, enviarMid) {
        if (modo === "banos") return buscarBanos(filtro, enviarMid);
        if (modo === "tiposcama") return buscarTiposCama(filtro, enviarMid);
        return buscarHabitaciones(filtro, enviarMid);
    }

    function fechaCampo(valor) {
        if (!valor) return "";
        var s = String(valor);
        return s.length >= 10 ? s.substring(0, 10) : s;
    }

    function etiquetaTipoCama(fila) {
        return (fila.nombre || "") + " (" + (fila.anchoCm || 0) + " × " + (fila.largoCm || 0) + " cm)";
    }

    function opcionesTiposCamaDesdeFilas(filas) {
        return (filas || []).map(function (fila) {
            return { value: String(fila.id), text: etiquetaTipoCama(fila) };
        });
    }

    function opcionesTiposCama(catalogo) {
        return dependencias.aOpcion(catalogo.tiposCama || []);
    }

    /**
     * Obtiene las opciones de tipos de cama para un formulario, incluyendo la opción seleccionada aunque esté inactiva.
     * @param {Object} catalogo - El catálogo de tipos de cama.
     * @param {Object} cama - La cama seleccionada.
     * @returns {Promise<Array>} - Una promesa que resuelve con la lista de opciones de tipos de cama.
     */
    function opcionesTiposCamaParaFormulario(catalogo, cama) {
        var desdeCatalogo = opcionesTiposCama(catalogo);
        var promesa = desdeCatalogo.length
            ? Promise.resolve({ opciones: desdeCatalogo, filas: null })
            : mid("listartiposcama", { soloActivos: 1 }).then(function (resultado) {
                var filas = filasDeRespuesta(resultado);
                if (catalogo && filas.length) {
                    catalogo.tiposCama = filas.map(function (fila) {
                        return { id: fila.id, etiqueta: etiquetaTipoCama(fila), padreId: 0 };
                    });
                }
                return { opciones: opcionesTiposCamaDesdeFilas(filas), filas: filas };
            });
        return promesa.then(function (paquete) {
            var lista = paquete.opciones.slice();
            if (cama && cama.tipoCamaId && !lista.some(function (o) { return o.value === String(cama.tipoCamaId); })) {
                var texto = cama.tipoCamaNombre
                    ? cama.tipoCamaNombre + " (" + (cama.tipoCamaAnchoCm || "?") + " × " + (cama.tipoCamaLargoCm || "?") + " cm)"
                    : ("Tipo " + cama.tipoCamaId);
                lista.push({ value: String(cama.tipoCamaId), text: texto + " (inactivo)" });
            }
            return lista;
        });
    }

    function opcionesTiposInstalacion(catalogo) {
        return dependencias.aOpcion(catalogo.tiposInstalacion || []);
    }

    function filaHabitacion(fila) {
        return {
            acciones: fila,
            codigo: fila.nombre || "",
            sexo: fila.sexo || "",
            bano: fila.banoNombre || "—",
            pabellon: fila.pabellonNombre || "",
            modulo: fila.moduloNombre || "",
            camas: fila.cantidadCamas,
            habilitadas: (fila.camasHabilitadas || 0) + " / " + (fila.cantidadCamas || 0),
            turnos: siNo(fila.permiteUsoPorTurnos),
            exclusivo: siNo(fila.permiteUsoExclusivo),
            estado: fila.estado || "",
            _fila: fila
        };
    }

    function filaBano(fila) {
        return {
            acciones: fila,
            codigo: fila.codigoNombre || "",
            ubicacion: fila.ubicacion || "",
            sexo: fila.tipoSexo || "",
            estado: fila.estado || "",
            habitaciones: fila.habitacionesVinculadas || 0,
            _fila: fila
        };
    }

    function filaTipoCama(fila) {
        var medidas = (fila.anchoCm || 0) + " × " + (fila.largoCm || 0) + " cm";
        return {
            acciones: fila,
            nombre: fila.nombre || "",
            medidas: medidas,
            camas: fila.camasVinculadas || 0,
            estado: fila.isActive ? "Activo" : "Inactivo",
            _fila: fila
        };
    }

    function fila(origen, modo) {
        if (modo === "banos") return filaBano(origen);
        if (modo === "tiposcama") return filaTipoCama(origen);
        return filaHabitacion(origen);
    }

    function columnaDatos(clave) {
        return { data: clave, render: renderizadorCeldaTruncada() };
    }

    function columnaAcciones(crearAcciones, modo) {
        return {
            data: "acciones",
            orderable: false,
            defaultContent: "",
            render: function () { return ""; },
            createdCell: function (td, cellData, rowData) {
                var registro = rowData && rowData._fila != null ? rowData : { _fila: cellData };
                td.replaceChildren(crearAcciones(registro, modo));
            }
        };
    }

    function columnas(modo, crearAcciones) {
        if (modo === "tiposcama") {
            return ["acciones", "nombre", "medidas", "camas", "estado"].map(function (clave) {
                if (clave !== "acciones") return columnaDatos(clave);
                return columnaAcciones(crearAcciones, modo);
            });
        }
        if (modo === "banos") {
            return ["acciones", "codigo", "ubicacion", "sexo", "estado", "habitaciones"].map(function (clave) {
                if (clave !== "acciones") return columnaDatos(clave);
                return columnaAcciones(crearAcciones, modo);
            });
        }
        return ["acciones", "codigo", "sexo", "bano", "pabellon", "modulo", "camas", "habilitadas", "turnos", "exclusivo", "estado"].map(function (clave) {
            if (clave !== "acciones") return columnaDatos(clave);
            return columnaAcciones(crearAcciones, modo);
        });
    }

    /**
     * Enlaza los selectores de pabellón y módulo en un formulario, actualizando las opciones de módulo según el pabellón seleccionado.
     * @param {HTMLFormElement} form - El formulario que contiene los selectores.
     * @param {Object} catalogo - El catálogo con los pabellones y módulos disponibles.
     * @param {string|number} pabellonInicial - El valor inicial del pabellón.
     * @param {string|number} moduloInicial - El valor inicial del módulo.
     */
    function enlazarPabellonModulo(form, catalogo, pabellonInicial, moduloInicial) {
        var pabellon = form.querySelector("[name='pabellonId']");
        var modulo = form.querySelector("[name='moduloId']");
        if (!pabellon || !modulo) return;
        function actualizarModulos() {
            var opciones = modulosDePabellon(catalogo, pabellon.value);
            modulo.replaceChildren(new Option("Seleccione", ""));
            opciones.forEach(function (op) {
                modulo.add(new Option(op.text, op.value));
            });
            if (moduloInicial && opciones.some(function (o) { return String(o.value) === String(moduloInicial); })) {
                modulo.value = String(moduloInicial);
            }
            dependencias.actualizarSelector(modulo);
        }
        pabellon.addEventListener("change", actualizarModulos);
        if (pabellonInicial) pabellon.value = String(pabellonInicial);
        dependencias.actualizarSelector(pabellon);
        actualizarModulos();
    }

    function abrirNuevaHabitacion() {
        dependencias.prepararCatalogo("habitaciones").then(function () {
            abrirFormularioHabitacion("crear", null);
        }).catch(function (error) { dependencias.mostrarAviso(error.message, "error"); });
    }

    function abrirEdicionHabitacion(fila) {
        abrirFormularioHabitacion("editar", fila);
    }

    function actualizarSelectBanosCompatible(form, sexoHabitacion, valorPreferido) {
        var select = form.querySelector("[name='banoId']");
        if (!select) return Promise.resolve();
        return mid("listarbanos", { soloActivos: 1, sexoHabitacion: sexoHabitacion || "" })
            .then(filasDeRespuesta)
            .then(function (filas) {
                var actual = valorPreferido != null ? String(valorPreferido) : select.value;
                select.replaceChildren();
                var vacio = document.createElement("option");
                vacio.value = "";
                vacio.textContent = "—";
                select.append(vacio);
                dependencias.aOpcion(filas.map(function (b) {
                    return {
                        id: b.id,
                        etiqueta: b.codigoNombre || b.CodigoNombre || ("Baño " + b.id)
                    };
                })).forEach(function (op) {
                    var opt = document.createElement("option");
                    opt.value = op.value;
                    opt.textContent = op.text;
                    select.append(opt);
                });
                if (actual && Array.from(select.options).some(function (o) { return o.value === actual; })) {
                    select.value = actual;
                } else {
                    select.value = "";
                }
                dependencias.actualizarSelector(select);
            });
    }

    /**
     * Abre el formulario de creación o edición de una habitación.
     * @param {string} opcion - La opción de formulario ("crear" o "editar").
     * @param {Object|null} fila - La fila de datos de la habitación a editar, o null para crear una nueva.
     */
    function abrirFormularioHabitacion(opcion, fila) {
        var catalogo = obtenerCatalogo() || { pabellones: [], modulos: [], sexos: [], estadosHabitacion: [], tiposInstalacion: [], banos: [] };
        var esAlta = opcion === "crear";
        var titulo = esAlta ? "Nueva habitación" : "Editar habitación";
        var estados = opcionesEstado(catalogo);
        var estadoDefecto = fila && fila.estado
            ? fila.estado
            : (estados[0] ? estados[0].value : "D");
        var form = dependencias.formulario([
            dependencias.seccion("Ubicación", [
                dependencias.campo("pabellonId", "Pabellón", "select", dependencias.aOpcion(catalogo.pabellones), {
                    requerido: true,
                    valor: fila ? fila.pabellonId : ""
                }),
                dependencias.campo("moduloId", "Módulo", "select", [], { requerido: true, valor: fila ? fila.moduloId : "" }),
                dependencias.campo("nombre", "Código / nombre", "text", [], { requerido: true, valor: fila ? fila.nombre : "" })
            ]),
            dependencias.seccion("Características", [
                dependencias.campo("sexo", "Género", "select", opcionesSexo(catalogo), { requerido: true, valor: fila ? fila.sexo : "" }),
                dependencias.campo("tipoInstalacionId", "Tipo de alojamiento", "select", opcionesTiposInstalacion(catalogo), {
                    requerido: true,
                    valor: fila && fila.tipoInstalacionId ? fila.tipoInstalacionId : ""
                }),
                dependencias.campo("banoId", "Baño", "select", [{ value: "", text: "—" }], { valor: fila && fila.banoId ? fila.banoId : "" }),
                dependencias.campo("cantidadCamas", "N° camas", "number", [], { requerido: true, valor: fila ? fila.cantidadCamas : 1 }),
                dependencias.campo("estado", "Estado", "select", estados, {
                    sinVacio: estados.length > 0,
                    valor: estadoDefecto
                }),
                dependencias.campo("minutosMin", "Minutos higienización", "number", [], { valor: 0 })
            ]),
            dependencias.seccion("Opciones", [
                dependencias.campo("isReservable", "Reservable", "select", [
                    { value: "1", text: "Sí" },
                    { value: "0", text: "No" }
                ], { valor: fila && fila.isReservable === false ? "0" : "1" }),
                dependencias.campo("usoPorTurnos", "Uso por turnos", "select", [
                    { value: "0", text: "No" },
                    { value: "1", text: "Sí" }
                ], { valor: fila && fila.permiteUsoPorTurnos ? "1" : "0" }),
                dependencias.campo("usoExclusivo", "Uso exclusivo", "select", [
                    { value: "0", text: "No" },
                    { value: "1", text: "Sí" }
                ], { valor: fila && fila.permiteUsoExclusivo ? "1" : "0" })
            ])
        ], "Guardar", true, function (datos) {
            var payload = {
                opcion: opcion,
                id: fila ? fila.id : 0,
                moduloId: dependencias.numero(datos.moduloId),
                nombre: (datos.nombre || "").trim(),
                sexo: datos.sexo,
                tipoInstalacionId: dependencias.numero(datos.tipoInstalacionId),
                banoId: dependencias.numero(datos.banoId) || null,
                cantidadCamas: dependencias.numero(datos.cantidadCamas) || 1,
                estado: datos.estado,
                isReservable: datos.isReservable === "1",
                usoPorTurnos: datos.usoPorTurnos === "1",
                usoExclusivo: datos.usoExclusivo === "1",
                minutosMin: dependencias.numero(datos.minutosMin) || 0,
                tiempoHigienizacionMin: dependencias.numero(datos.minutosMin) || 0
            };
            return mid(opcion, payload).then(function (resultado) {
                if (dependencias.invalidarCatalogoHabitacion) dependencias.invalidarCatalogoHabitacion();
                var id = fila ? fila.id : (resultado && resultado.id);
                return refrescarFilaEnListado(id, "habitaciones");
            }).then(function () {
                dependencias.mostrarAviso("Habitación guardada.", "success");
            });
        });
        enlazarPabellonModulo(form, catalogo, fila ? fila.pabellonId : null, fila ? fila.moduloId : null);
        var sexoCampo = form.querySelector("[name='sexo']");
        function sincronizarBanosCompatibles(valorBano) {
            var sexo = sexoCampo ? sexoCampo.value : (fila ? fila.sexo : "");
            var preferido = valorBano != null ? valorBano : (fila && fila.banoId ? fila.banoId : "");
            return actualizarSelectBanosCompatible(form, sexo, preferido);
        }
        if (sexoCampo) {
            sexoCampo.addEventListener("change", function () {
                sincronizarBanosCompatibles("").catch(function (error) {
                    dependencias.mostrarAviso(error.message, "error");
                });
            });
        }
        sincronizarBanosCompatibles(fila && fila.banoId ? fila.banoId : "").catch(function (error) {
            dependencias.mostrarAviso(error.message, "error");
        });
        if (!esAlta && fila) {
            mid("obtener", { id: fila.id }).then(function (det) {
                var min = form.querySelector("[name='minutosMin']");
                if (min) min.value = String(det.tiempoHigienizacionMin || det.minutosMin || 0);
                if (det.banoId) {
                    sincronizarBanosCompatibles(det.banoId).catch(function () { });
                }
                if (det.tipoInstalacionId) {
                    var tipoAloj = form.querySelector("[name='tipoInstalacionId']");
                    if (tipoAloj) {
                        tipoAloj.value = String(det.tipoInstalacionId);
                        dependencias.actualizarSelector(tipoAloj);
                    }
                }
            }).catch(function () { });
        }
        dependencias.abrirPanel(titulo, form);
    }

    function abrirNuevoBano() {
        abrirFormularioBano("crearbano", null);
    }

    function abrirEdicionBano(fila) {
        abrirFormularioBano("editarbano", fila);
    }

    function abrirFormularioBano(opcion, fila) {
        var esAlta = opcion === "crearbano";
        var titulo = esAlta ? "Nuevo baño" : "Editar baño";
        var form = dependencias.formulario([
            dependencias.seccion("", [
                dependencias.campo("codigoNombre", "Código", "text", [], { requerido: true, valor: fila ? fila.codigoNombre : "" }),
                dependencias.campo("ubicacion", "Ubicación", "text", [], { requerido: true, valor: fila ? fila.ubicacion : "" }),
                dependencias.campo("tipoSexo", "Tipo sexo", "select", opcionesTipoSexoBano(), {
                    requerido: true,
                    sinVacio: true,
                    valor: tipoSexoBanoParaFormulario(fila ? fila.tipoSexo : "MIXTO")
                })
            ])
        ], "Guardar", true, function (datos) {
            return mid(opcion, {
                id: fila ? fila.id : 0,
                codigoNombre: (datos.codigoNombre || "").trim(),
                ubicacion: (datos.ubicacion || "").trim(),
                tipoSexo: datos.tipoSexo
            }).then(function (resultado) {
                if (dependencias.invalidarCatalogoHabitacion) dependencias.invalidarCatalogoHabitacion();
                var id = fila ? fila.id : (resultado && resultado.id);
                return refrescarFilaEnListado(id, "banos");
            }).then(function () {
                dependencias.mostrarAviso("Baño guardado.", "success");
            });
        });
        dependencias.abrirPanel(titulo, form);
    }

    function inactivarHabitacion(id) {
        return mid("inactivar", { id: id }).then(function () {
            return refrescarFilaEnListado(id, "habitaciones");
        }).then(function () {
            dependencias.mostrarAviso("Habitación inactivada.", "success");
        });
    }

    function inactivarBano(id) {
        return mid("inactivarbano", { id: id }).then(function () {
            if (dependencias.invalidarCatalogoHabitacion) dependencias.invalidarCatalogoHabitacion();
            return refrescarFilaEnListado(id, "banos");
        }).then(function () {
            dependencias.mostrarAviso("Baño inactivado.", "success");
        });
    }

    function activarBano(id) {
        return mid("activarbano", { id: id }).then(function () {
            if (dependencias.invalidarCatalogoHabitacion) dependencias.invalidarCatalogoHabitacion();
            return refrescarFilaEnListado(id, "banos");
        }).then(function () {
            dependencias.mostrarAviso("Baño activado.", "success");
        });
    }

    function banoEstaActivo(fila) {
        var estadoActivo = String(fila.estado || "").toUpperCase() === "ACTIVO";
        if (fila.isActive === true || fila.isActive === 1) return true;
        if (fila.isActive === false || fila.isActive === 0) return estadoActivo;
        return estadoActivo;
    }

    function alternarEstadoBano(fila) {
        if (banoEstaActivo(fila)) return inactivarBano(fila.id);
        return activarBano(fila.id);
    }

    function tipoCamaEstaActivo(fila) {
        return fila.isActive === true || fila.isActive === 1;
    }

    function debeOcultarPorFiltro(nodo, modo, fila) {
        var f = nodo._filtro || {};
        if (modo === "habitaciones") {
            var soloActivas = dependencias.numero(f.soloActivas);
            if (soloActivas === 1 && (fila.isActive === false || fila.isActive === 0)) return true;
        }
        if (modo === "banos") {
            var soloActivos = dependencias.numero(f.soloActivos);
            if (soloActivos === 1 && !banoEstaActivo(fila)) return true;
        }
        if (modo === "tiposcama") {
            var soloTipos = dependencias.numero(f.soloActivos);
            if (soloTipos === 1 && !tipoCamaEstaActivo(fila)) return true;
        }
        return false;
    }

    function obtenerFilaListado(id, modo) {
        if (modo === "habitaciones") {
            return mid("listar", {
                habitacionId: id,
                soloActivas: 0,
                pabellonId: 0,
                moduloId: 0
            }).then(filasDeRespuesta).then(function (filas) { return filas[0] || null; });
        }
        if (modo === "banos") {
            return mid("listarbanos", { banoId: id, soloActivos: 0 }).then(filasDeRespuesta).then(function (filas) {
                return filas[0] || null;
            });
        }
        if (modo === "tiposcama") {
            return mid("listartiposcama", { tipoCamaId: id, soloActivos: 0 }).then(filasDeRespuesta).then(function (filas) {
                return filas[0] || null;
            });
        }
        return Promise.resolve(null);
    }

    function refrescarFilaEnListado(id, modo) {
        var ctx = contextoListadoVisible();
        if (!ctx || ctx.modo !== modo || !sincronizacionListado) {
            return recargarModuloVisible();
        }
        return obtenerFilaListado(id, modo).then(function (fila) {
            if (!fila || debeOcultarPorFiltro(ctx.nodo, modo, fila)) {
                sincronizacionListado.quitarFila(ctx.nodo, id);
                return;
            }
            sincronizacionListado.sincronizarFila(ctx.nodo, id, fila, modo);
        }).catch(function () {
            return recargarModuloVisible();
        });
    }

    function abrirNuevoTipoCama() {
        abrirFormularioTipoCama("creartipocama", null);
    }

    function abrirEdicionTipoCama(fila) {
        abrirFormularioTipoCama("editartipocama", fila);
    }

    function abrirFormularioTipoCama(opcion, fila) {
        var esAlta = opcion === "creartipocama";
        var titulo = esAlta ? "Nuevo tipo de cama" : "Editar tipo de cama";
        var form = dependencias.formulario([
            dependencias.seccion("", [
                dependencias.campo("nombre", "Nombre (ej. 1 plaza)", "text", [], {
                    requerido: true,
                    valor: fila ? fila.nombre : ""
                }),
                dependencias.campo("anchoCm", "Ancho (cm)", "number", [], {
                    requerido: true,
                    valor: fila ? fila.anchoCm : ""
                }),
                dependencias.campo("largoCm", "Largo (cm)", "number", [], {
                    requerido: true,
                    valor: fila ? fila.largoCm : ""
                })
            ])
        ], "Guardar", true, function (datos) {
            return mid(opcion, {
                id: fila ? fila.id : 0,
                nombre: (datos.nombre || "").trim(),
                anchoCm: dependencias.numero(datos.anchoCm),
                largoCm: dependencias.numero(datos.largoCm)
            }).then(function (resultado) {
                if (dependencias.invalidarCatalogoHabitacion) dependencias.invalidarCatalogoHabitacion();
                var id = fila ? fila.id : (resultado && resultado.id);
                return refrescarFilaEnListado(id, "tiposcama");
            }).then(function () {
                dependencias.mostrarAviso("Tipo de cama guardado.", "success");
            });
        });
        dependencias.abrirPanel(titulo, form);
    }

    function inactivarTipoCama(id) {
        return mid("inactivartipocama", { id: id }).then(function () {
            if (dependencias.invalidarCatalogoHabitacion) dependencias.invalidarCatalogoHabitacion();
            return refrescarFilaEnListado(id, "tiposcama");
        }).then(function () {
            dependencias.mostrarAviso("Tipo de cama inactivado.", "success");
        });
    }

    function activarTipoCama(id) {
        return mid("activartipocama", { id: id }).then(function () {
            if (dependencias.invalidarCatalogoHabitacion) dependencias.invalidarCatalogoHabitacion();
            return refrescarFilaEnListado(id, "tiposcama");
        }).then(function () {
            dependencias.mostrarAviso("Tipo de cama activado.", "success");
        });
    }

    function alternarEstadoTipoCama(fila) {
        if (tipoCamaEstaActivo(fila)) return inactivarTipoCama(fila.id);
        return activarTipoCama(fila.id);
    }

    function abrirCamasHabitacion(fila) {
        dependencias.prepararCatalogo("habitaciones").then(function () {
            var catalogo = obtenerCatalogo() || { tiposCama: [] };
            return mid("listarcamas", { habitacionId: fila.id, soloActivas: 0 }).then(function (resultado) {
                var camas = resultado.filas || [];
                var contenedor = document.createElement("div");
                contenedor.className = "panel-camas-habitacion";
                var tituloHab = document.createElement("p");
                tituloHab.textContent = "Habitación " + (fila.nombre || fila.id) + " — inventario por plaza";
                contenedor.appendChild(tituloHab);
                if (!camas.length) {
                    var vacio = document.createElement("p");
                    vacio.textContent = "No hay camas activas. Guarde la habitación con N° camas para generarlas.";
                    contenedor.appendChild(vacio);
                }
                camas.forEach(function (cama) {
                    var tarjeta = document.createElement("div");
                    tarjeta.className = "tarjeta-cama";
                    var resumen = document.createElement("p");
                    var tipo = cama.tipoCamaNombre
                        ? cama.tipoCamaNombre + " (" + (cama.tipoCamaAnchoCm || "?") + "×" + (cama.tipoCamaLargoCm || "?") + " cm)"
                        : "Sin tipo asignado";
                    var estadoPlaza = cama.isActive === false || cama.isActive === 0 ? " — Plaza inactiva (IsActive)" : "";
                    resumen.textContent = (cama.codigoCama || "Cama") + " — " + tipo
                        + (cama.habilitada ? " — Habilitada" : " — No habilitada")
                        + estadoPlaza;
                    tarjeta.appendChild(resumen);
                    var editar = dependencias.boton ? dependencias.boton("Editar", "accion-fila", function () {
                        abrirFormularioCama(fila, cama, catalogo);
                    }) : document.createElement("button");
                    if (!dependencias.boton) {
                        editar.textContent = "Editar";
                        editar.addEventListener("click", function () { abrirFormularioCama(fila, cama, catalogo); });
                    }
                    tarjeta.appendChild(editar);
                    contenedor.appendChild(tarjeta);
                });
                dependencias.abrirPanel("Camas de la habitación", contenedor);
            });
        }).catch(function (error) { dependencias.mostrarAviso(error.message, "error"); });
    }

    function abrirFormularioCama(habitacion, cama, catalogo) {
        opcionesTiposCamaParaFormulario(catalogo, cama).then(function (tiposOpts) {
            var form = dependencias.formulario([
                dependencias.seccion("Plaza", [
                    dependencias.campo("codigoCama", "Código", "text", [], {
                        requerido: true,
                        valor: cama.codigoCama || ""
                    }),
                    dependencias.campo("tipoCamaId", "Tipo de cama", "select", tiposOpts, {
                        valor: cama.tipoCamaId ? String(cama.tipoCamaId) : ""
                    }),
                    dependencias.campo("estado", "Estado", "select", [
                        { value: "1", text: "1 — Activa" },
                        { value: "0", text: "0 — Inactiva" }
                    ], {
                        valor: (cama.habilitada && cama.isActive !== false && cama.isActive !== 0) ? "1" : "0"
                    })
                ])
            ], "Guardar", true, function (datos) {
                return mid("guardarcama", {
                    id: cama.id,
                    habitacionId: habitacion.id,
                    codigoCama: (datos.codigoCama || "").trim(),
                    tipoCamaId: dependencias.numero(datos.tipoCamaId) || null,
                    habilitada: datos.estado === "1",
                    inactivo: datos.estado !== "1",
                    orden: cama.orden || 0
                }).then(function () {
                    dependencias.mostrarAviso("Cama guardada.", "success");
                    return abrirCamasHabitacion(habitacion);
                });
            });
            dependencias.abrirPanel("Editar cama — " + (habitacion.nombre || ""), form);
        }).catch(function (error) {
            dependencias.mostrarAviso(error.message, "error");
        });
    }

  function pintarResultadoImportacion(contenedor, datos) {
        contenedor.replaceChildren();
        var rechazadas = (datos.filas || []).filter(function (fila) { return !fila.procesada; });
        var titulo = document.createElement("h3");
        titulo.textContent = "Resultado de la importación";
        var resumen = document.createElement("dl");
        resumen.className = "importacion-resumen";
        [
            ["Total de filas", datos.filas.length],
            ["Procesadas", datos.filas.length - rechazadas.length],
            ["No procesadas", rechazadas.length]
        ].forEach(function (dato) {
            var tarjeta = document.createElement("div");
            var etiqueta = document.createElement("dt");
            var cantidad = document.createElement("dd");
            etiqueta.textContent = dato[0];
            cantidad.textContent = dato[1];
            tarjeta.append(etiqueta, cantidad);
            resumen.append(tarjeta);
        });
        contenedor.append(titulo, resumen);
        if (!rechazadas.length) {
            var completo = document.createElement("p");
            completo.className = "importacion-completa";
            completo.textContent = "No hay filas pendientes de revisión.";
            contenedor.append(completo);
            return;
        }
        dependencias.mostrarAviso("Hay filas de la importación pendientes de revisión.", "error");
        var subtitulo = document.createElement("h4");
        subtitulo.textContent = "Detalle de filas no procesadas";
        var lista = document.createElement("ol");
        lista.className = "importacion-errores";
        rechazadas.forEach(function (x) {
            var item = document.createElement("li");
            var fila = document.createElement("span");
            fila.className = "importacion-fila";
            fila.textContent = "Fila " + x.numeroFila;
            var mensaje = document.createElement("span");
            mensaje.textContent = x.mensaje;
            item.append(fila, mensaje);
            lista.append(item);
        });
        contenedor.append(subtitulo, lista);
    }

    function abrirImportacionCamas() {
        var form = document.querySelector("form[data-formulario='importacion-camas']");
        if (!form) {
            dependencias.mostrarAviso("No se encontró el formulario de importación en la página.", "error");
            return;
        }
        var clon = form.cloneNode(true);
        clon.hidden = false;
        clon.removeAttribute("aria-hidden");
        var resultado = clon.querySelector(".importacion-resultado");
        var importar = clon.querySelector("button[type='submit']");
        clon.querySelector("[data-accion='cerrar-panel']").addEventListener("click", dependencias.cerrarPanel);
        clon.addEventListener("submit", function (evento) {
            evento.preventDefault();
            if (!clon.reportValidity()) return;
            var archivoInput = clon.querySelector("input[name='archivo']");
            if (!archivoInput.files[0]) return;
            importar.disabled = true;
            resultado.replaceChildren();
            dependencias.enviarArchivo(rutaMid, archivoInput.files[0], {}).then(function (info) {
                var datos = info.registros || info;
                pintarResultadoImportacion(resultado, datos);
                var activo = document.querySelector(".modulo.modulo-habitaciones:not([hidden])");
                if (activo) dependencias.cargar(activo.dataset.id, recargaSinBloqueo);
            }).catch(function (error) {
                dependencias.mostrarAviso(error.message, "error");
            }).finally(function () { importar.disabled = false; });
        });
        dependencias.abrirPanel("Carga masiva de camas", clon);
    }

    return {
        filtros: filtros,
        filtroInicial: filtroInicial,
        buscar: buscar,
        fila: fila,
        columnas: columnas,
        abrirNuevaHabitacion: abrirNuevaHabitacion,
        abrirNuevoBano: abrirNuevoBano,
        abrirEdicionHabitacion: abrirEdicionHabitacion,
        abrirEdicionBano: abrirEdicionBano,
        inactivarHabitacion: inactivarHabitacion,
        inactivarBano: inactivarBano,
        activarBano: activarBano,
        alternarEstadoBano: alternarEstadoBano,
        abrirNuevoTipoCama: abrirNuevoTipoCama,
        abrirEdicionTipoCama: abrirEdicionTipoCama,
        alternarEstadoTipoCama: alternarEstadoTipoCama,
        abrirCamasHabitacion: abrirCamasHabitacion,
        abrirImportacionCamas: abrirImportacionCamas,
        enlazarSincronizacionListado: enlazarSincronizacionListado
    };
}