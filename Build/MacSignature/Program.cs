using MacSignature;

// thin <folder> <arm64|x64>            removes the parts of other processors from all libraries in the folder
// seal <bundle.app> [link=target ...]  signs the bundle. The links are added later, when it is packed
try
{
    switch (args)
    {
        case ["thin", var folder, "arm64" or "x64"]:
            uint processor = args[2] == "arm64" ? MachFile.Arm64 : MachFile.X64;
            foreach (string file in Directory.EnumerateFiles(folder, "*.dylib", SearchOption.AllDirectories))
            {
                byte[] data = File.ReadAllBytes(file), thin = MachFile.Thin(data, processor, Path.GetFileName(file));
                if (thin.Length == data.Length) continue;
                File.WriteAllBytes(file, thin);
                Console.WriteLine($"  {Path.GetFileName(file)}: {data.Length >> 20} MB, now {thin.Length >> 20} MB");
            }
            return 0;
        case ["seal", var bundle, .. var links] when links.All(l => l.Contains('=')):
            AppBundle.Seal(bundle, links.Select(l => l.Split('=', 2)).ToDictionary(l => l[0], l => l[1]));
            Console.WriteLine($"  {Path.GetFileName(bundle)} is signed.");
            return 0;
        default:
            Console.Error.WriteLine("Usage: MacSignature thin <folder> <arm64|x64> | seal <bundle.app> [link=target ...]");
            return 2;
    }
}
catch (Exception ex) when (ex is InvalidDataException or IOException or UnauthorizedAccessException)
{
    Console.Error.WriteLine(ex.Message);
    return 1;
}
