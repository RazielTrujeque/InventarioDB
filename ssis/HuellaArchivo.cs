// Script Task "Calcular huella" (paquete R2_Conteos_B.dtsx)
public void Main()
{
    try
    {
        string ruta = Dts.Variables["User::RutaArchivo"].Value.ToString();
        if (!System.IO.File.Exists(ruta))
            throw new System.IO.FileNotFoundException(
                "No se encontró el archivo. ¿El Foreach está en 'Completo'? Ruta recibida: " + ruta);

        using (var sha = System.Security.Cryptography.SHA256.Create())
        using (var archivo = System.IO.File.OpenRead(ruta))
        {
            byte[] huella = sha.ComputeHash(archivo);
            Dts.Variables["User::HashArchivo"].Value = System.BitConverter.ToString(huella).Replace("-", "");
        }
        Dts.Variables["User::NombreArchivo"].Value = System.IO.Path.GetFileName(ruta);
        Dts.TaskResult = (int)ScriptResults.Success;
    }
    catch (System.Exception ex)
    {
        // Deja el error completo en la ventana Salida / pestaña Progreso
        Dts.Events.FireError(0, "Calcular huella", ex.ToString(), "", 0);
        Dts.TaskResult = (int)ScriptResults.Failure;
    }
}
