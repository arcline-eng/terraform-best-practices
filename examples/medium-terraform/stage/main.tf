terraform {
  required_version = ">= 1.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 4.0"
    }
  }

  backend "s3" {
    bucket         = "my-terraform-state-bucket"
    key            = "medium-terraform/stage/terraform.tfstate"
    region         = "eu-west-1"
    encrypt        = true
    dynamodb_table = "terraform-state-lock"
  }
}

provider "aws" {
  region = "eu-west-1"

  allowed_account_ids = var.allowed_account_ids
}

module "network" {
  source = "../modules/network"

  name = var.name
  cidr = var.cidr
  azs  = var.azs

  public_subnets = var.public_subnets
}

module "alb" {
  source  = "terraform-aws-modules/alb/aws"
  version = "~> 9.0"

  name               = "${var.name}-alb"
  load_balancer_type = "application"

  vpc_id  = module.network.vpc_id
  subnets = module.network.public_subnet_ids

  security_group_ingress_rules = {
    all_http = {
      from_port   = 80
      to_port     = 80
      ip_protocol = "tcp"
      cidr_ipv4   = "0.0.0.0/0"
    }
  }

  security_group_egress_rules = {
    all = {
      ip_protocol = "-1"
      cidr_ipv4   = "0.0.0.0/0"
    }
  }

  tags = {
    Terraform   = "true"
    Environment = "stage"
  }
}

module "compute" {
  source = "../modules/compute"

  name        = var.name
  environment = "stage"

  instance_type  = var.instance_type
  instance_count = var.instance_count

  vpc_id                 = module.network.vpc_id
  subnet_ids             = module.network.public_subnet_ids
  alb_security_group_ids = [module.alb.security_group_id]
}