-- 0090_indice_pago_atencion_local.sql
-- "Mis ventas y ganancias" seguía dando "canceling statement due to statement timeout" en
-- Semana/Mes incluso después del fix de 0085 (que resolvió la subconsulta duplicada). EXPLAIN
-- ANALYZE (contra la sesión real de una empleada, con RLS activo) mostró el verdadero cuello de
-- botella: la subconsulta lateral de vista_comision sobre `pago` filtra por
-- `atencion_id = coalesce(a_serv.id, a_prod.id)`, pero la única fila restrictiva de RLS que
-- añade 0050 (multi-local) sobre esa misma tabla usa `local_id = fn_local_id()` — y Postgres,
-- sin un índice que cubra las DOS condiciones a la vez, elegía el índice por local_id (miles de
-- pagos del salón entero, compartido entre 13 locales en esta base) y descartaba a mano cientos
-- de filas por cada una de las comisiones del periodo. 268.000 de 273.000 buffers leídos en el
-- EXPLAIN real eran justo ese paso — ni siquiera ANALYZE (refrescar estadísticas) lo arregló,
-- porque no es un problema de estadísticas: es que no existía un índice objetivamente mejor que
-- el planner pudiera preferir.
--
-- Este índice compuesto SÍ cubre ambas condiciones en un solo index scan, dejando esa
-- subconsulta en "unos pocos registros" en vez de "todos los pagos del local, filtrados uno por
-- uno" — sin tocar ninguna política ni función, solo dándole al planner una opción
-- objetivamente más barata.

create index if not exists pago_atencion_local_idx on pago (atencion_id, local_id);
