// Script Component (transformación) "Normalizar y validar formato"
// En Visual Studio en español el método es Entrada0_ProcessInputRow(Entrada0Buffer Row).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

[Microsoft.SqlServer.Dts.Pipeline.SSISScriptComponentEntryPointAttribute]
public class ScriptMain : UserComponent
{
    private int fila = 1;                                   // línea 1 = encabezado
    private static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

    // = dbo.fn_LimpiarTexto: tab y espacio duro a espacio, quita saltos, recorta y junta espacios
    private static string Limpiar(string t)
    {
        if (t == null) return null;
        t = t.Replace('\t', ' ').Replace(' ', ' ').Replace("\r", "").Replace("\n", "").Trim();
        while (t.Contains("  ")) t = t.Replace("  ", " ");
        return t.Length == 0 ? null : t;
    }

    // = dbo.fn_NormalizarCodigo: sin espacios de control, MAYÚSCULAS, sin - ni * al final
    private static string NormalizarCodigo(string c)
    {
        if (c == null) return null;
        c = c.Replace("\t", "").Replace(" ", "").Replace("\r", "").Replace("\n", "").Trim().ToUpperInvariant();
        while (c.Length > 0 && (c[c.Length - 1] == '-' || c[c.Length - 1] == '*'))
            c = c.Substring(0, c.Length - 1).TrimEnd(' ');
        return c.Length == 0 ? null : c;
    }

    // = dbo.fn_ClaveNombreB: limpio, sin acentos (la Ñ se conserva) y en MAYÚSCULAS
    private const string ConAcento = "áéíóúüàèìòùÁÉÍÓÚÜÀÈÌÒÙ";
    private const string SinAcento = "aeiouuaeiouAEIOUUAEIOU";
    private static string ClaveNombre(string t)
    {
        t = Limpiar(t);
        if (t == null) return null;
        var sb = new StringBuilder(t.Length);
        foreach (char ch in t)
        {
            int i = ConAcento.IndexOf(ch);
            sb.Append(i >= 0 ? SinAcento[i] : ch);
        }
        return sb.ToString().ToUpperInvariant();
    }

    // = dbo.fn_TextoADecimal: quita comas, $, espacios; DECIMAL(18,4)
    private static decimal? TextoADecimal(string t)
    {
        if (t == null) return null;
        t = t.Replace(",", "").Replace("$", "").Replace(" ", "").Replace("\t", "").Replace(" ", "");
        if (t.Length == 0) return null;
        decimal v;
        if (!decimal.TryParse(t, NumberStyles.AllowLeadingSign | NumberStyles.AllowDecimalPoint, Inv, out v)) return null;
        v = Math.Round(v, 4, MidpointRounding.AwayFromZero);
        if (Math.Abs(v) >= 100000000000000m) return null;   // no cabe en DECIMAL(18,4)
        return v;
    }

    // = dbo.fn_TextoAFecha: aaaa-mm-dd (estilo 23) o dd/mm/aaaa (estilo 103); ignora la hora
    private static DateTime? TextoAFecha(string t)
    {
        if (t == null) return null;
        t = t.Replace('\t', ' ').Replace(' ', ' ').Trim();
        if (t.Length == 0) return null;
        int espacio = t.IndexOf(' ');
        if (espacio > 0) t = t.Substring(0, espacio);
        DateTime d;
        bool ok = Regex.IsMatch(t, @"^\d{4}-\d")
            ? DateTime.TryParseExact(t, new[] { "yyyy-MM-dd", "yyyy-M-d" }, Inv, DateTimeStyles.None, out d)
            : DateTime.TryParseExact(t, new[] { "dd/MM/yyyy", "d/M/yyyy" }, Inv, DateTimeStyles.None, out d);
        if (ok) return d.Date;
        return null;
    }

    private static string Cortar(string t, int largo)
    {
        if (t == null) return null;
        return t.Length <= largo ? t : t.Substring(0, largo);
    }

    public override void Input0_ProcessInputRow(Input0Buffer Row)
    {
        fila++;
        string codigoTxt  = Row.Codigo_IsNull      ? null : Row.Codigo;
        string areaTxt    = Row.Area_IsNull        ? null : Row.Area;
        string seccionTxt = Row.Seccion_IsNull     ? null : Row.Seccion;
        string cantTxt    = Row.Cantidad_IsNull    ? null : Row.Cantidad;
        string usuarioTxt = Row.Usuario_IsNull     ? null : Row.Usuario;
        string fechaTxt   = Row.FechaConteo_IsNull ? null : Row.FechaConteo;
        string tipoTxt    = Row.Tipo_IsNull        ? null : Row.Tipo;
        string motivoTxt  = Row.Motivo_IsNull      ? null : Row.Motivo;

        string codigo   = Limpiar(codigoTxt);
        string area     = Limpiar(areaTxt);
        string seccion  = Limpiar(seccionTxt);
        string cantidadL = Limpiar(cantTxt);
        string usuario  = Limpiar(usuarioTxt);
        string fechaL   = Limpiar(fechaTxt);
        string tipoL    = Limpiar(tipoTxt);
        string tipo     = tipoL == null ? null : tipoL.ToUpperInvariant();
        string motivo   = Limpiar(motivoTxt);
        decimal? cantidad = TextoADecimal(cantTxt);
        DateTime? fecha   = TextoAFecha(fechaTxt);

        // Mismos errores de formato y en el mismo orden que usp_CargarConteos (variante A)
        var errores = new List<string>();
        if (codigo == null) errores.Add("Código vacío");
        if (area == null || seccion == null) errores.Add("Área o sección vacía");
        if ((area != null && area.Length > 50) || (seccion != null && seccion.Length > 50))
            errores.Add("Área o sección mayor a 50 caracteres");
        if (cantidadL == null) errores.Add("Cantidad vacía");
        else if (cantidad == null) errores.Add("Cantidad no es un número");
        if (usuario == null) errores.Add("Usuario vacío");
        else if (usuario.Length > 30) errores.Add("Usuario mayor a 30 caracteres");
        if (fechaL != null && fecha == null) errores.Add("Fecha de conteo inválida (se espera aaaa-mm-dd)");
        if (tipo == null || (tipo != "CONTEO" && tipo != "AJUSTE")) errores.Add("Tipo debe ser CONTEO o AJUSTE");
        if (motivo != null && motivo.Length > 200) errores.Add("Motivo mayor a 200 caracteres");

        Row.FilaOrigen = fila;

        string clave = NormalizarCodigo(codigoTxt);
        if (clave == null) Row.CodigoClave_IsNull = true; else Row.CodigoClave = Cortar(clave, 100);
        string ak = ClaveNombre(areaTxt);
        if (ak == null) Row.AreaClave_IsNull = true; else Row.AreaClave = Cortar(ak, 100);
        string sk = ClaveNombre(seccionTxt);
        if (sk == null) Row.SeccionClave_IsNull = true; else Row.SeccionClave = Cortar(sk, 100);
        if (usuario == null) Row.UsuarioClave_IsNull = true; else Row.UsuarioClave = Cortar(usuario.ToLowerInvariant(), 100);
        if (tipo == null) Row.TipoLimpio_IsNull = true; else Row.TipoLimpio = Cortar(tipo, 10);
        if (motivo == null) Row.MotivoLimpio_IsNull = true; else Row.MotivoLimpio = Cortar(motivo, 200);
        if (cantidad.HasValue) Row.CantidadNum = cantidad.Value; else Row.CantidadNum_IsNull = true;
        if (fecha.HasValue) Row.FechaConteoDt = fecha.Value; else Row.FechaConteoDt_IsNull = true;

        // Igual que la variante A: CONCAT_WS(' | ', ISNULL(limpio, '') ...)
        string[] partes = { codigo, area, seccion, cantidadL, usuario, fechaL, tipoL, motivo };
        for (int i = 0; i < partes.Length; i++) if (partes[i] == null) partes[i] = "";
        Row.DatosFila = Cortar(string.Join(" | ", partes), 4000);

        Row.Causa = errores.Count > 0 ? Cortar(string.Join("; ", errores), 400) : "";
    }
}
