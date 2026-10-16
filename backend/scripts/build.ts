// Apply serialized, forward-only migrations using the deployment's database credentials.
// Preview builds must not alter the production database.
if (process.env.VERCEL_ENV === 'production') await import('./migrate.js');
