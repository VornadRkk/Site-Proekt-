using DateAndTime.Api.Domain;
using DateAndTime.Api.Services;
using Microsoft.EntityFrameworkCore;

namespace DateAndTime.Api.Data;

public static class DatabaseInitializer
{
    public static async Task InitializeAsync(AppDbContext db, IConfiguration configuration, PasswordHasher hasher)
    {

        if (!await db.EventTypes.AnyAsync())
        {
            db.EventTypes.AddRange(
                new EventType { Id = Guid.NewGuid(), Code = "celebration", Name = "Праздник" },
                new EventType { Id = Guid.NewGuid(), Code = "theatre", Name = "Театральная программа" },
                new EventType { Id = Guid.NewGuid(), Code = "birthday", Name = "День рождения" },
                new EventType { Id = Guid.NewGuid(), Code = "wedding", Name = "Свадьба" },
                new EventType { Id = Guid.NewGuid(), Code = "corporate", Name = "Корпоратив" },
                new EventType { Id = Guid.NewGuid(), Code = "other", Name = "Другое" });
            await db.SaveChangesAsync();
        }

        var demoEnabled = configuration.GetValue<bool>("DemoUsers:Enabled");
        if (!demoEnabled && !await db.Users.AnyAsync())
        {
            var email = configuration["Admin:Email"] ?? "admin@dateandtime.local";
            var password = configuration["Admin:Password"];
            if (string.IsNullOrWhiteSpace(password) || password.Length is < 12 or > 128)
                throw new InvalidOperationException("Admin:Password must contain between 12 and 128 characters before the first API start.");
            db.Users.Add(new User { Id = Guid.NewGuid(), Email = email.Trim().ToLowerInvariant(), DisplayName = "Администратор", PasswordHash = hasher.Hash(password), Role = UserRole.Admin, CreatedAtUtc = DateTime.UtcNow });
            await db.SaveChangesAsync();
        }

        // Explicitly configured demonstration accounts. Existing accounts are never promoted or reset.
        if (demoEnabled)
        {
            var emails = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var role in new[] { UserRole.Client, UserRole.Manager, UserRole.Admin })
            {
                var email = configuration[$"DemoUsers:{role}:Email"]?.Trim().ToLowerInvariant();
                var password = configuration[$"DemoUsers:{role}:Password"];
                if (string.IsNullOrWhiteSpace(email) || email.Length > 254 ||
                    !new System.ComponentModel.DataAnnotations.EmailAddressAttribute().IsValid(email) ||
                    string.IsNullOrWhiteSpace(password) || password.Length is < 12 or > 128)
                    throw new InvalidOperationException($"Configure a valid email and password for demo role {role}.");
                if (!emails.Add(email))
                    throw new InvalidOperationException("Demo roles must have distinct email addresses.");

                var existing = await db.Users.SingleOrDefaultAsync(user => user.Email == email);
                if (existing is not null)
                {
                    if (existing.Role != role || !existing.IsActive || !hasher.Verify(password, existing.PasswordHash))
                        throw new InvalidOperationException($"Demo account conflict for role {role}. Use a separate account.");
                    continue;
                }

                db.Users.Add(new User
                {
                    Id = Guid.NewGuid(), Email = email, DisplayName = role switch
                    {
                        UserRole.Admin => "Тестовый администратор",
                        UserRole.Manager => "Тестовый менеджер",
                        _ => "Тестовый клиент"
                    },
                    PasswordHash = hasher.Hash(password), Role = role, CreatedAtUtc = DateTime.UtcNow
                });
            }
            await db.SaveChangesAsync();
        }
    }
}
