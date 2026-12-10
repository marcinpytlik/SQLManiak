USE TriggerMonitoringLab;
GO
DISABLE TRIGGER dbo.trg_Orders ON dbo.Orders;
SELECT 'direct disable' AS scenario,is_disabled FROM sys.triggers WHERE name=N'trg_Orders';
DISABLE TRIGGER dbo.trg_Orders ON dbo.Orders;
ENABLE TRIGGER dbo.trg_Orders ON dbo.Orders;
ALTER TABLE dbo.Orders DISABLE TRIGGER trg_Orders;
SELECT 'alter table disable' AS scenario,is_disabled FROM sys.triggers WHERE name=N'trg_Orders';
ALTER TABLE dbo.Orders ENABLE TRIGGER trg_Orders;
DISABLE TRIGGER ALL ON dbo.Orders;
SELECT 'all disable' AS scenario,is_disabled FROM sys.triggers WHERE name=N'trg_Orders';
ENABLE TRIGGER ALL ON dbo.Orders;
EXEC dbo.DisableOrdersTrigger;
SELECT 'procedure' AS scenario,is_disabled FROM sys.triggers WHERE name=N'trg_Orders';
ENABLE TRIGGER dbo.trg_Orders ON dbo.Orders;
EXEC sys.sp_executesql N'DISABLE TRIGGER dbo.trg_Orders ON dbo.Orders;';
SELECT 'dynamic' AS scenario,is_disabled FROM sys.triggers WHERE name=N'trg_Orders';
ENABLE TRIGGER dbo.trg_Orders ON dbo.Orders;
BEGIN TRANSACTION;
DISABLE TRIGGER dbo.trg_Orders ON dbo.Orders;
ROLLBACK TRANSACTION;
SELECT 'rollback' AS scenario,is_disabled FROM sys.triggers WHERE name=N'trg_Orders';
DISABLE TRIGGER dbo.trg_Orders ON dbo.Orders;
GO
ALTER TRIGGER dbo.trg_Orders ON dbo.Orders AFTER INSERT AS BEGIN SET NOCOUNT ON; END;
GO
SELECT 'alter trigger' AS scenario,is_disabled FROM sys.triggers WHERE name=N'trg_Orders';
