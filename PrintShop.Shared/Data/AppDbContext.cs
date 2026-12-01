using Microsoft.EntityFrameworkCore;
using PrintShop.Data.Entities;

namespace PrintShop.Data;

public class AppDbContext(DbContextOptions<AppDbContext> options) : DbContext(options)
{
    public DbSet<LookupItem> LookupItems => Set<LookupItem>();
    public DbSet<AppSetting> AppSettings => Set<AppSetting>();
    public DbSet<Material> Materials => Set<Material>();
    public DbSet<Sale> Sales => Set<Sale>();
    public DbSet<Expense> Expenses => Set<Expense>();
    public DbSet<ServicePrice> ServicePrices => Set<ServicePrice>();
    public DbSet<CostingSheet> CostingSheets => Set<CostingSheet>();
    public DbSet<CostingMaterialLine> CostingMaterialLines => Set<CostingMaterialLine>();
    public DbSet<CostingOperationLine> CostingOperationLines => Set<CostingOperationLine>();

    protected override void ConfigureConventions(ModelConfigurationBuilder configurationBuilder)
    {
        // SQLite has no real decimal type; REAL keeps ORDER BY / comparisons working.
        configurationBuilder.Properties<decimal>().HaveConversion<double>();
        configurationBuilder.Properties<PaymentStatus>().HaveConversion<string>();
    }

    protected override void OnModelCreating(ModelBuilder m)
    {
        m.Entity<AppSetting>().HasKey(x => x.Key);
        m.Entity<LookupItem>().HasIndex(x => new { x.GroupName, x.Value }).IsUnique();
        m.Entity<Material>().HasIndex(x => x.Name);
        m.Entity<Sale>().HasIndex(x => x.Date);
        m.Entity<Expense>().HasIndex(x => x.Date);
        m.Entity<ServicePrice>().HasIndex(x => x.Category);

        m.Entity<CostingSheet>().HasMany(x => x.Materials).WithOne(x => x.Sheet)
            .HasForeignKey(x => x.SheetId).OnDelete(DeleteBehavior.Cascade);
        m.Entity<CostingSheet>().HasMany(x => x.Operations).WithOne(x => x.Sheet)
            .HasForeignKey(x => x.SheetId).OnDelete(DeleteBehavior.Cascade);
        m.Entity<CostingMaterialLine>().HasOne(x => x.Material).WithMany()
            .HasForeignKey(x => x.MaterialId).OnDelete(DeleteBehavior.Restrict);
    }

    public override int SaveChanges(bool acceptAllChangesOnSuccess)
    {
        Stamp();
        return base.SaveChanges(acceptAllChangesOnSuccess);
    }

    public override Task<int> SaveChangesAsync(bool acceptAllChangesOnSuccess, CancellationToken cancellationToken = default)
    {
        Stamp();
        return base.SaveChangesAsync(acceptAllChangesOnSuccess, cancellationToken);
    }

    /// <summary>Single place for UpdatedAt and the computed Total columns.</summary>
    private void Stamp()
    {
        var now = DateTime.UtcNow;
        foreach (var entry in ChangeTracker.Entries())
        {
            if (entry.State is not (EntityState.Added or EntityState.Modified)) continue;

            if (entry.Entity is EntityBase eb && entry.State == EntityState.Modified)
                eb.UpdatedAt = now;

            switch (entry.Entity)
            {
                case Sale s: s.Total = s.Quantity * s.UnitPrice; break;
                case Expense x: x.Total = x.Quantity * x.UnitCost; break;
            }
        }
    }
}