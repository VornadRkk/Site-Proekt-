using System.Security.Cryptography;

namespace DateAndTime.Api.Services;

public sealed class PasswordHasher
{
    private const int Iterations = 120_000;
    private const int MaximumIterations = 1_000_000;
    private const int SaltLength = 16;
    private const int KeyLength = 32;
    private const int MaximumPasswordLength = 128;
    private static readonly byte[] DummySalt = RandomNumberGenerator.GetBytes(SaltLength);

    public string Hash(string password)
    {
        if (string.IsNullOrEmpty(password) || password.Length > MaximumPasswordLength)
            throw new ArgumentException("Password must contain between 1 and 128 characters.", nameof(password));

        var salt = RandomNumberGenerator.GetBytes(SaltLength);
        var key = Rfc2898DeriveBytes.Pbkdf2(password, salt, Iterations, HashAlgorithmName.SHA256, KeyLength);
        return $"pbkdf2-sha256${Iterations}${Convert.ToBase64String(salt)}${Convert.ToBase64String(key)}";
    }

    public bool Verify(string password, string? encoded)
    {
        if (string.IsNullOrEmpty(password) || password.Length > MaximumPasswordLength) return false;

        if (!TryReadHash(encoded, out var iterations, out var salt, out var expected))
        {
            // Unknown users incur the same PBKDF2 work as an incorrect password.
            _ = Rfc2898DeriveBytes.Pbkdf2(password, DummySalt, Iterations, HashAlgorithmName.SHA256, KeyLength);
            return false;
        }

        var actual = Rfc2898DeriveBytes.Pbkdf2(password, salt, iterations, HashAlgorithmName.SHA256, KeyLength);
        return CryptographicOperations.FixedTimeEquals(actual, expected);
    }

    private static bool TryReadHash(string? encoded, out int iterations, out byte[] salt, out byte[] expected)
    {
        iterations = 0;
        salt = expected = [];
        if (string.IsNullOrEmpty(encoded) || encoded.Length > 300) return false;

        var parts = encoded.Split('$');
        if (parts.Length != 4 || parts[0] != "pbkdf2-sha256" ||
            !int.TryParse(parts[1], out iterations) || iterations < Iterations || iterations > MaximumIterations)
            return false;

        try
        {
            salt = Convert.FromBase64String(parts[2]);
            expected = Convert.FromBase64String(parts[3]);
            return salt.Length == SaltLength && expected.Length == KeyLength;
        }
        catch (FormatException)
        {
            return false;
        }
    }
}
