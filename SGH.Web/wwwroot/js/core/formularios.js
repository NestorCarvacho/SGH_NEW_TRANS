var UMBRAL_OPCIONES_SELECT2 = 15;

(function bloquearPickerNativoSelect2() {
    if (typeof window === "undefined" || window._sghBloqueoPickerSelect2) return;
    window._sghBloqueoPickerSelect2 = true;
    if (typeof HTMLSelectElement === "undefined" || !HTMLSelectElement.prototype.showPicker) return;
    var original = HTMLSelectElement.prototype.showPicker;
    HTMLSelectElement.prototype.showPicker = function () {
        if (this.classList && this.classList.contains("select2-hidden-accessible")) return;
        return original.call(this);
    };
})();

export function selectUsaSelect2(select) {
    if (!select || !select.classList.contains("selector-buscable")) return false;
    if (select.getAttribute("data-catalogo")) return true;
    if (select.getAttribute("data-select2") === "1") return true;
    return select.options.length > UMBRAL_OPCIONES_SELECT2;
}

export function crearFormularios(dependencias) {
    function seccion(titulo, campos) {
        return { titulo: titulo, campos: campos };
    }

    function campo(nombre, etiqueta, tipo, opciones, extra) {
        extra = extra || {};
        return {
            nombre: nombre,
            etiqueta: etiqueta,
            tipo: tipo || "text",
            opciones: opciones || [],
            ancho: tipo === "textarea" || extra.ancho,
            sinVacio: extra.sinVacio,
            soloLectura: extra.soloLectura,
            deshabilitado: extra.deshabilitado,
            requerido: extra.requerido,
            valor: extra.valor,
            controlesCantidad: extra.controlesCantidad,
            interruptor: extra.interruptor
        };
    }

    function boton(texto, clase, alClick) {
        var elemento = document.createElement("button");
        elemento.type = alClick ? "button" : "submit";
        elemento.className = clase;
        elemento.textContent = texto;
        if (alClick) elemento.addEventListener("click", alClick);
        return elemento;
    }

    function opcionesDe(definicion) {
        return (definicion.opciones || []).map(function (opcion) {
            if (typeof opcion === "string") return { value: opcion, text: opcion };
            return { value: String(opcion.value), text: opcion.text, padre: opcion.padre == null ? "" : String(opcion.padre) };
        });
    }

    function aOpcion(lista) {
        return (lista || []).map(function (opcion) {
            return { value: opcion.id, text: opcion.etiqueta, padre: opcion.padreId };
        });
    }

    function leer(form) {
        var datos = {};
        form.querySelectorAll("input, select, textarea").forEach(function (control) {
            if (!control.name || control.disabled) return;
            if (control.type === "checkbox") {
                datos[control.name] = control.checked;
                return;
            }
            datos[control.name] = control.value;
        });
        return datos;
    }

    function campoVisual(definicion, vacio) {
        if (definicion.tipo === "hidden") {
            var oculto = document.createElement("input");
            oculto.type = "hidden";
            if (definicion.nombre) oculto.name = definicion.nombre;
            if (definicion.valor !== undefined && definicion.valor !== null) oculto.value = definicion.valor;
            return oculto;
        }
        var etiqueta = document.createElement("label");
        var claseCampo = "campo" + (definicion.ancho ? " campo-ancho" : "");
        if (definicion.tipo === "checkbox" && definicion.interruptor) claseCampo += " campo-interruptor";
        etiqueta.className = claseCampo;
        var texto = document.createElement("span");
        texto.textContent = definicion.etiqueta;
        if (definicion.soloLectura || definicion.deshabilitado) {
            var estado = document.createElement("span");
            estado.className = "campo-estado";
            estado.textContent = definicion.deshabilitado ? "Bloqueado" : "Solo lectura";
            texto.append(" ", estado);
        }
        var control;
        if (definicion.tipo === "select") {
            control = document.createElement("select");
            control._opciones = opcionesDe(definicion);
            var vacioExtra = definicion.sinVacio ? 0 : 1;
            var totalOpciones = control._opciones.length + vacioExtra;
            if (definicion.busqueda === true || totalOpciones > UMBRAL_OPCIONES_SELECT2) {
                control.className = "selector-buscable";
            }
            if (!definicion.sinVacio) {
                var todos = document.createElement("option");
                todos.value = "";
                todos.textContent = vacio;
                control.append(todos);
            }
            control._opciones.forEach(function (opcion) {
                var item = document.createElement("option");
                item.value = opcion.value;
                item.textContent = opcion.text;
                item.disabled = opcion.deshabilitado === true;
                if (item.disabled) item.setAttribute("aria-disabled", "true");
                control.append(item);
            });
            if (definicion.valor !== undefined && definicion.valor !== null) control.value = definicion.valor;
        } else if (definicion.tipo === "textarea") {
            control = document.createElement("textarea");
        } else {
            control = document.createElement("input");
            control.type = definicion.tipo || "text";
        }
        if (definicion.controlesCantidad) {
            var inputCantidad = control;
            inputCantidad.min = "0";
            var controlCantidad = document.createElement("span");
            controlCantidad.className = "campo-cantidad";
            var disminuir = boton("-", "campo-cantidad-boton", function () {
                var valor = Number.parseInt(inputCantidad.value, 10) || 0;
                inputCantidad.value = String(Math.max(0, valor - 1));
                inputCantidad.dispatchEvent(new Event("input", { bubbles: true }));
            });
            disminuir.setAttribute("aria-label", "Disminuir " + definicion.etiqueta);
            var aumentar = boton("+", "campo-cantidad-boton", function () {
                var valor = Number.parseInt(inputCantidad.value, 10) || 0;
                inputCantidad.value = String(valor + 1);
                inputCantidad.dispatchEvent(new Event("input", { bubbles: true }));
            });
            aumentar.setAttribute("aria-label", "Aumentar " + definicion.etiqueta);
            controlCantidad.append(disminuir, control, aumentar);
            control = controlCantidad;
        }
        var elemento = definicion.controlesCantidad ? control.querySelector("input") : control;
        if (definicion.soloLectura) elemento.readOnly = true;
        if (definicion.deshabilitado) elemento.disabled = true;
        if (definicion.nombre) elemento.name = definicion.nombre;
        if (definicion.tipo === "checkbox") {
            elemento.checked = definicion.valor === true || definicion.valor === "true" || definicion.valor === "1";
            if (definicion.interruptor) elemento.setAttribute("role", "switch");
        } else if (definicion.valor !== undefined && definicion.valor !== null && definicion.valor !== "") {
            elemento.value = definicion.valor;
        }
        if ((definicion.tipo === "date" || definicion.tipo === "month" || definicion.tipo === "datetime-local")
            && !definicion.soloLectura && !definicion.deshabilitado) {
            var linea = document.createElement("span");
            linea.className = "campo-fecha";
            var ahora = document.createElement("button");
            ahora.type = "button";
            ahora.className = "campo-ahora";
            var conHora = definicion.tipo === "datetime-local";
            ahora.textContent = conHora ? "Ahora" : "Hoy";
            ahora.addEventListener("click", function () {
                elemento.value = dependencias.momentoLocal(conHora);
                elemento.dispatchEvent(new Event("input", { bubbles: true }));
            });
            linea.append(elemento, ahora);
            etiqueta.append(texto, linea);
            return etiqueta;
        }
        etiqueta.append(texto, control);
        return etiqueta;
    }

    function textoSelect2(texto) {
        return window.SGHI18n ? window.SGHI18n.traducir(texto) : texto;
    }

    function limpiarContenedorSelect2(select) {
        var hermano = select.nextElementSibling;
        while (hermano && hermano.classList && hermano.classList.contains("select2-container")) {
            var eliminar = hermano;
            hermano = hermano.nextElementSibling;
            eliminar.remove();
        }
    }

    function destruirUnSelect(select) {
        if (!window.jQuery || !window.jQuery.fn.select2) return;
        var elemento = window.jQuery(select);
        if (elemento.hasClass("select2-hidden-accessible")) {
            try {
                elemento.select2("close");
            } catch (ignorar) { /* sin instancia activa */ }
            try {
                elemento.select2("destroy");
            } catch (ignorar) { /* destruido o inconsistente */ }
        }
        limpiarContenedorSelect2(select);
        if (select._sghSelect2Mousedown) {
            select.removeEventListener("mousedown", select._sghSelect2Mousedown, true);
            select._sghSelect2Mousedown = null;
        }
    }

    function destruirSelectores(form) {
        if (!form) return;
        form.querySelectorAll("select.selector-buscable").forEach(destruirUnSelect);
    }

    function padreDesplegableSelect2(select) {
        var padre = window.jQuery(select).closest(".campo");
        if (!padre.length) padre = window.jQuery(select).closest("form");
        if (!padre.length) padre = window.jQuery("#panel-cuerpo");
        if (!padre.length) padre = window.jQuery("#panel-lateral");
        return padre;
    }

    function enlazarBloqueosSelectNativo(select) {
        if (select._sghSelect2Mousedown) return;
        select._sghSelect2Mousedown = function (evento) {
            evento.preventDefault();
        };
        select.addEventListener("mousedown", select._sghSelect2Mousedown, true);
        select.setAttribute("tabindex", "-1");
    }

    function iniciarSelect2En(select) {
        if (!window.jQuery || !window.jQuery.fn.select2 || !selectUsaSelect2(select)) return;
        var valor = select.value;
        destruirUnSelect(select);
        var elemento = window.jQuery(select);
        elemento.select2({
            width: "100%",
            minimumResultsForSearch: 0,
            language: {
                noResults: function () { return textoSelect2("Sin resultados"); },
                searching: function () { return textoSelect2("Buscando..."); }
            },
            dropdownParent: padreDesplegableSelect2(select)
        });
        elemento.off("select2:select.sgh select2:unselect.sgh select2:open.sgh");
        elemento.on("select2:select.sgh select2:unselect.sgh", function () {
            this.dispatchEvent(new Event("change", { bubbles: true }));
        });
        elemento.on("select2:open.sgh", function () {
            var nativo = this;
            nativo.blur();
            window.setTimeout(function () {
                var instancia = elemento.data("select2");
                if (!instancia || !instancia.$dropdown) return;
                var busqueda = instancia.$dropdown.find(".select2-search__field");
                if (busqueda.length) busqueda.trigger("focus");
            }, 0);
        });
        enlazarBloqueosSelectNativo(select);
        if (valor != null && valor !== "") select.value = valor;
        elemento.trigger("change.select2");
    }

    function inicializarSelectores(form) {
        if (!form) return;
        destruirSelectores(form);
        form.querySelectorAll("select.selector-buscable").forEach(function (select) {
            if (selectUsaSelect2(select)) iniciarSelect2En(select);
        });
    }

    function actualizarSelector(select) {
        if (!select) return;
        if (selectUsaSelect2(select)) iniciarSelect2En(select);
    }

    function crear(secciones, accion, esAlta, alEnviar, opciones) {
        opciones = opciones || {};
        var form = document.createElement("form");
        form.className = "formulario";
        var error = document.createElement("p");
        error.className = "formulario-error";
        error.hidden = true;
        form.append(error);
        secciones.forEach(function (grupo) {
            if (grupo.titulo) {
                var titulo = document.createElement("h3");
                titulo.className = "formulario-titulo";
                titulo.textContent = grupo.titulo;
                form.append(titulo);
            }
            var grilla = document.createElement("div");
            grilla.className = "formulario-grilla";
            grupo.campos.forEach(function (definicion) {
                grilla.append(campoVisual(definicion, esAlta ? "Seleccione" : "Todos"));
            });
            form.append(grilla);
        });
        inicializarSelectores(form);
        dependencias.enlazar(form);
        var pie = document.createElement("div");
        pie.className = "formulario-pie";
        var soloConsulta = !!opciones.soloConsulta;
        var guardar = soloConsulta ? null : boton(accion, "boton-primario", null);
        if (soloConsulta) {
            pie.append(boton("Cerrar", "boton-primario", dependencias.cerrarPanel));
        } else {
            pie.append(boton("Cancelar", "boton-secundario", dependencias.cerrarPanel), guardar);
        }
        form.append(pie);
        var actualizarEstado = function () {
            if (soloConsulta || !guardar) return;
            var valido = true;
            secciones.forEach(function (grupo) {
                grupo.campos.forEach(function (definicion) {
                    if (!definicion.requerido) return;
                    var control = form.querySelector("[name='" + definicion.nombre + "']");
                    var completo = control && String(control.value || "").trim() !== "";
                    var campoEtiqueta = control ? control.closest(".campo") : null;
                    if (campoEtiqueta) campoEtiqueta.classList.toggle("campo-error", !completo);
                    if (control) control.setAttribute("aria-invalid", completo ? "false" : "true");
                    if (!completo) valido = false;
                });
            });
            guardar.disabled = !valido;
        };
        form.addEventListener("input", actualizarEstado);
        form.addEventListener("change", actualizarEstado);
        actualizarEstado();
        window.setTimeout(actualizarEstado, 0);
        form.addEventListener("submit", function (evento) {
            evento.preventDefault();
            if (soloConsulta) {
                dependencias.cerrarPanel();
                return;
            }
            form.classList.add("validar");
            actualizarEstado();
            if (guardar.disabled) return;
            var promesa = alEnviar ? alEnviar(leer(form)) : null;
            if (!promesa || !promesa.then) {
                dependencias.cerrarPanel();
                return;
            }
            promesa.then(function () { dependencias.cerrarPanel(); }).catch(function (fallo) {
                dependencias.mostrarAviso(fallo.message, "error");
            });
        });
        return form;
    }

    function contenido(origen) {
        var valor = typeof origen === "function" ? origen() : origen;
        if (!valor) return [];
        if (valor.length && valor[0].campos) return valor;
        return [seccion("Criterios", valor)];
    }

    return {
        formulario: crear,
        campo: campo,
        boton: boton,
        seccion: seccion,
        contenido: contenido,
        aOpcion: aOpcion,
        inicializarSelectores: inicializarSelectores,
        destruirSelectores: destruirSelectores,
        actualizarSelector: actualizarSelector,
        leer: leer
    };
}
