-- ============================================================
-- Fix: tiendas_proteger_columnas()
-- Cambio: en el INSERT de un vendedor normal, tambien se
-- reinician promedio_estrellas y total_valoraciones a 0.
-- No toca politicas, datos ni columnas. Admins y funciones
-- internas (admin_aprobar_tienda, etc.) pasan igual que antes.
-- Guardar en la carpeta Sql del proyecto.
-- ============================================================

create or replace function public.tiendas_proteger_columnas()
 returns trigger
 language plpgsql
 set search_path to 'public'
as $function$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if public.es_admin() or public.admin_tiene_permiso('aprobar_tiendas') then
    return new;
  end if;

  if tg_op = 'INSERT' then
    new.estado := 'pending';
    new.plan_expira_en := null;
    new.puntos_totales := 0;
    new.puntos_semanales := 0;
    new.promedio_estrellas := 0;
    new.total_valoraciones := 0;
  elsif new.plan is distinct from old.plan
     or new.estado is distinct from old.estado
     or new.plan_expira_en is distinct from old.plan_expira_en
     or new.ultima_activacion is distinct from old.ultima_activacion
     or new.puntos_totales is distinct from old.puntos_totales
     or new.puntos_semanales is distinct from old.puntos_semanales
     or new.plan_gratis_usado is distinct from old.plan_gratis_usado
     or new.promedio_estrellas is distinct from old.promedio_estrellas
     or new.total_valoraciones is distinct from old.total_valoraciones then
    raise exception 'CAMPO_PROTEGIDO: ese dato solo lo cambia el administrador.';
  end if;
  return new;
end;
$function$;


-- ============================================================
-- PARA DESHACER: ejecutar esto (version original)
-- ============================================================
/*
CREATE OR REPLACE FUNCTION public.tiendas_proteger_columnas()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
BEGIN
  IF current_user NOT IN ('authenticated', 'anon') THEN
    RETURN NEW;
  END IF;
  IF public.es_admin() OR public.admin_tiene_permiso('aprobar_tiendas') THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    NEW.estado := 'pending';
    NEW.plan_expira_en := NULL;
    NEW.puntos_totales := 0;
    NEW.puntos_semanales := 0;
  ELSIF NEW.plan IS DISTINCT FROM OLD.plan
     OR NEW.estado IS DISTINCT FROM OLD.estado
     OR NEW.plan_expira_en IS DISTINCT FROM OLD.plan_expira_en
     OR NEW.ultima_activacion IS DISTINCT FROM OLD.ultima_activacion
     OR NEW.puntos_totales IS DISTINCT FROM OLD.puntos_totales
     OR NEW.puntos_semanales IS DISTINCT FROM OLD.puntos_semanales
     OR NEW.plan_gratis_usado IS DISTINCT FROM OLD.plan_gratis_usado
     OR NEW.promedio_estrellas IS DISTINCT FROM OLD.promedio_estrellas
     OR NEW.total_valoraciones IS DISTINCT FROM OLD.total_valoraciones THEN
    RAISE EXCEPTION 'CAMPO_PROTEGIDO: ese dato solo lo cambia el administrador.';
  END IF;
  RETURN NEW;
END;
$function$;
*/
