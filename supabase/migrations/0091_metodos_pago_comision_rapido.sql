-- 0091_metodos_pago_comision_rapido.sql
-- "Mis ventas y ganancias" seguía en timeout en Semana/Mes después de 0085 y 0090. EXPLAIN
-- ANALYZE con la sesión real de una empleada (RLS activo) mostró que ~98% del tiempo (15 s) era
-- la subconsulta lateral de metodos_pago sobre `pago`: con RLS, cada pago candidato evalúa las
-- políticas de la tabla (fn_atencion_visible, sedes, local) y el planner insiste en recorrer los
-- pagos de TODO el local por local_id, descartando cientos por cada comisión — ni el índice
-- compuesto de 0090 ni ANALYZE / statistics 1000 lo hicieron cambiar de camino.
--
-- Arreglo: metodos_pago sale de una función SECURITY DEFINER que primero autoriza UNA vez por
-- comisión (mismo local, y admin / caja / dueña de la comisión) y después lee los pagos de esa
-- atención directo por índice, sin re-evaluar RLS pago por pago. Mismo resultado que antes (la
-- empleada ya podía ver esos pagos vía fn_atencion_visible: es su propia atención).
--
-- `create or replace view` (no drop): exige exactamente las mismas columnas, en el mismo orden y
-- tipo. Si en producción la vista tuviera otra forma, falla en vez de cambiarle columnas a nadie.

create or replace function fn_metodos_pago_comision(p_comision_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with co as (
    select c.valor, coalesce(ase.atencion_id, ap.atencion_id) as atencion_id
    from comision c
    left join atencion_servicio ase on ase.id = c.atencion_servicio_id
    left join atencion_producto ap on ap.id = c.atencion_producto_id
    where c.id = p_comision_id
      and c.local_id = fn_local_id()
      and (c.profesional_id = fn_mi_profesional_id() or fn_es_admin() or fn_tiene_permiso('puede_caja'))
  ),
  pg as (
    select p.metodo, p.monto, nullif(sum(p.monto) over (), 0) as total, co.valor
    from co
    join pago p on p.atencion_id = co.atencion_id
  )
  select jsonb_agg(jsonb_build_object('metodo', pg.metodo, 'monto', round(pg.valor * pg.monto / pg.total, 2)))
  from pg
$$;

grant execute on function fn_metodos_pago_comision(uuid) to authenticated;

create or replace view vista_comision with (security_invoker = true) as
select
  co.id, co.atencion_servicio_id, co.atencion_producto_id, co.profesional_id, co.base_calculo,
  co.valor, co.estado, co.creado_en,
  coalesce(a_serv.id, a_prod.id) as atencion_id,
  ase.nombre_snapshot as servicio_nombre,
  ap.nombre as producto_nombre,
  coalesce(a_serv.cliente_id, a_prod.cliente_id) as cliente_id,
  c.nombre as cliente_nombre,
  fn_metodos_pago_comision(co.id) as metodos_pago
from comision co
left join atencion_servicio ase on ase.id = co.atencion_servicio_id
left join atencion a_serv on a_serv.id = ase.atencion_id
left join atencion_producto ap on ap.id = co.atencion_producto_id
left join atencion a_prod on a_prod.id = ap.atencion_id
join cliente c on c.id = coalesce(a_serv.cliente_id, a_prod.cliente_id);
