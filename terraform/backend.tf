terraform {
  required_version = ">= 1.0.0"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
    # Previously used (random_id.suffix) but undeclared, so it floated to any version.
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
  
  # Uncomment and fill in appropriate values if you want to use S3 backend
  # backend "s3" {
  #   bucket         = "your-terraform-state-bucket"
  #   key            = "reacttreegoai/terraform.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "terraform-lock"
  #   encrypt        = true
  # }
}