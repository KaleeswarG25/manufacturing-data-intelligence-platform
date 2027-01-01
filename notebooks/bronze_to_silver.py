from pyspark.sql import SparkSession
from pyspark.sql.functions import (
    col,
    current_timestamp,
    lit,
    sum,
    count,
    avg
)

spark = SparkSession.builder \
    .appName("ManufacturingDataEngineering") \
    .getOrCreate()

LAKE_NAME = "<STORAGE_ACCOUNT_NAME>"

bronze_path = (
    f"abfss://bronze@{LAKE_NAME}.dfs.core.windows.net/"
    "supplier-orders/"
)

silver_path = (
    f"abfss://silver@{LAKE_NAME}.dfs.core.windows.net/"
    "supplier-orders/"
)

gold_path = (
    f"abfss://gold@{LAKE_NAME}.dfs.core.windows.net/"
    "supplier-summary/"
)

# Read raw supplier data
raw_df = (
    spark.read
    .option("header", True)
    .option("inferSchema", True)
    .csv(bronze_path)
)

# Remove invalid records
clean_df = (
    raw_df
    .filter(col("qty") > 0)
    .filter(col("unit_price") > 0)
    .withColumn(
        "total_value",
        col("qty") * col("unit_price")
    )
    .withColumn(
        "processed_at",
        current_timestamp()
    )
)

# Write Silver
clean_df.write \
    .mode("overwrite") \
    .parquet(silver_path)

# Generate Gold business aggregation
gold_df = (
    clean_df
    .groupBy("supplier", "plant")
    .agg(
        sum("qty").alias("total_quantity"),
        sum("total_value").alias("total_purchase_value"),
        count("order_id").alias("order_count"),
        avg("unit_price").alias("average_unit_price")
    )
)

gold_df.write \
    .mode("overwrite") \
    .parquet(gold_path)

print("Bronze to Silver transformation completed")
print("Silver to Gold transformation completed")

display(gold_df)
